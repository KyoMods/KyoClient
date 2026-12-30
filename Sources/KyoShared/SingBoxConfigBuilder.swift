// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import Foundation

public enum SingBoxConfigBuilder {
    public static func buildConfig(for node: ServerNode, settings: TunnelSettings) throws -> String {
        if node.proto == .customJSON, let raw = node.rawConfigJSON {
            return try normalizeCustomConfig(raw, settings: settings)
        }

        let remoteDNSAddress: String = {
            if settings.dnsPreset == .custom {
                let custom = settings.customDNSServer.trimmingCharacters(in: .whitespacesAndNewlines)
                return custom.isEmpty ? "1.1.1.1" : custom
            }
            return settings.dnsPreset.remoteServer
        }()

        let proxyOutbound = buildOutbound(for: node, tag: "proxy")

        var dnsServers: [[String: Any]] = []
        if remoteDNSAddress.hasPrefix("https://"),
           let url = URL(string: remoteDNSAddress),
           let host = url.host {
            var server: [String: Any] = [
                "type": "https",
                "tag": "dns-remote",
                "server": host,
                "server_port": url.port ?? 443,
                "path": url.path.isEmpty ? "/dns-query" : url.path,
            ]
            if settings.routingMode != .direct {
                server["detour"] = "proxy"
            }
            dnsServers.append(server)
        } else {
            var server: [String: Any] = [
                "type": "https",
                "tag": "dns-remote",
                "server": remoteDNSAddress,
                "server_port": 443,
                "path": "/dns-query",
            ]
            if settings.routingMode != .direct {
                server["detour"] = "proxy"
            }
            dnsServers.append(server)
        }

        dnsServers.append([
            "type": "udp",
            "tag": "dns-direct",
            "server": "77.88.8.8",
            "server_port": 53,
        ])

        var dnsRules: [[String: Any]] = []
        if settings.bypassLocalRU && settings.routingMode == .rule {
            dnsRules.append([
                "domain_suffix": [".ru", ".su", ".xn--p1ai", ".yandex", ".local"],
                "server": "dns-direct",
            ])
        }

        var tunAddresses = ["172.19.0.1/30"]
        if settings.enableIPv6 {
            tunAddresses.append("fdfe:dcba:9876::1/126")
        }

        let tunInbound: [String: Any] = [
            "type": "tun",
            "tag": "tun-in",
            "address": tunAddresses,
            "mtu": min(max(settings.mtu, 1280), 9000),
            "auto_route": true,
            "strict_route": false,
            "stack": "mixed",
        ]

        var routeRules: [[String: Any]] = []
        if settings.enableSniffing {
            routeRules.append(["action": "sniff"])
        }
        routeRules.append([
            "protocol": "dns",
            "action": "hijack-dns",
        ])
        if settings.bypassLAN || settings.routingMode == .rule {
            routeRules.append([
                "ip_is_private": true,
                "outbound": "direct",
            ])
        }
        if settings.bypassLocalRU && settings.routingMode == .rule {
            routeRules.append([
                "domain_suffix": [".ru", ".su", ".xn--p1ai", ".local"],
                "outbound": "direct",
            ])
        }

        let finalOutbound = settings.routingMode == .direct ? "direct" : "proxy"

        let config: [String: Any] = [
            "log": [
                "level": settings.debugLogs ? "debug" : "info",
                "timestamp": true,
            ],
            "dns": [
                "servers": dnsServers,
                "rules": dnsRules,
                "final": settings.routingMode == .direct ? "dns-direct" : "dns-remote",
                "independent_cache": true,
            ],
            "inbounds": [tunInbound],
            "outbounds": [
                proxyOutbound,
                [
                    "type": "direct",
                    "tag": "direct",
                ],
            ],
            "route": [
                "rules": routeRules,
                "default_domain_resolver": "dns-direct",
                "final": finalOutbound,
            ],
        ]

        let data = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys])
        guard let string = String(data: data, encoding: .utf8) else {
            throw ShareLinkParserError.invalidJSON("не удалось сериализовать конфиг sing-box")
        }
        return string
    }

    private static func normalizeCustomConfig(_ raw: String, settings: TunnelSettings) throws -> String {
        guard let data = raw.data(using: .utf8),
              var dict = (try JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw ShareLinkParserError.invalidJSON("конфиг должен быть JSON-объектом")
        }
        var inbounds = dict["inbounds"] as? [[String: Any]] ?? []
        let hasTun = inbounds.contains { ($0["type"] as? String) == "tun" }
        if !hasTun {
            var addresses = ["172.19.0.1/30"]
            if settings.enableIPv6 {
                addresses.append("fdfe:dcba:9876::1/126")
            }
            inbounds.insert([
                "type": "tun",
                "tag": "tun-in",
                "address": addresses,
                "mtu": min(max(settings.mtu, 1280), 9000),
                "auto_route": true,
                "strict_route": false,
                "stack": "mixed",
            ], at: 0)
            dict["inbounds"] = inbounds
        }
        let normalized = try JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys])
        guard let string = String(data: normalized, encoding: .utf8) else {
            throw ShareLinkParserError.invalidJSON("ошибка сериализации JSON")
        }
        return string
    }

    private static func buildOutbound(for node: ServerNode, tag: String) -> [String: Any] {
        var outbound: [String: Any] = [
            "tag": tag,
            "server": node.server,
            "server_port": node.port,
        ]

        switch node.proto {
        case .vless:
            outbound["type"] = "vless"
            outbound["uuid"] = node.uuid ?? ""
            if let flow = node.flow, !flow.isEmpty {
                outbound["flow"] = flow
            }
            if let tls = buildTLS(for: node) {
                outbound["tls"] = tls
            }
            if let transport = buildTransport(for: node) {
                outbound["transport"] = transport
            }

        case .vmess:
            outbound["type"] = "vmess"
            outbound["uuid"] = node.uuid ?? ""
            outbound["security"] = node.method ?? "auto"
            outbound["alter_id"] = node.alterID ?? 0
            if let tls = buildTLS(for: node) {
                outbound["tls"] = tls
            }
            if let transport = buildTransport(for: node) {
                outbound["transport"] = transport
            }

        case .trojan:
            outbound["type"] = "trojan"
            outbound["password"] = node.password ?? ""
            if let tls = buildTLS(for: node) {
                outbound["tls"] = tls
            }
            if let transport = buildTransport(for: node) {
                outbound["transport"] = transport
            }

        case .shadowsocks:
            outbound["type"] = "shadowsocks"
            outbound["method"] = node.method ?? "aes-256-gcm"
            outbound["password"] = node.password ?? ""

        case .hysteria2:
            outbound["type"] = "hysteria2"
            outbound["password"] = node.password ?? ""
            if let up = node.upMbps, up > 0 {
                outbound["up_mbps"] = up
            }
            if let down = node.downMbps, down > 0 {
                outbound["down_mbps"] = down
            }
            if let obfsType = node.obfsType, !obfsType.isEmpty,
               let obfsPassword = node.obfsPassword, !obfsPassword.isEmpty {
                outbound["obfs"] = [
                    "type": obfsType,
                    "password": obfsPassword,
                ]
            }
            if let tls = buildTLS(for: node) {
                outbound["tls"] = tls
            }

        case .tuic:
            outbound["type"] = "tuic"
            outbound["uuid"] = node.uuid ?? ""
            outbound["password"] = node.password ?? ""
            outbound["congestion_control"] = node.congestionControl ?? "bbr"
            outbound["udp_relay_mode"] = node.udpRelayMode ?? "native"
            if let tls = buildTLS(for: node) {
                outbound["tls"] = tls
            }

        case .customJSON:
            outbound["type"] = "direct"
        }

        return outbound
    }

    private static func buildTLS(for node: ServerNode) -> [String: Any]? {
        guard node.tlsEnabled || node.realityPublicKey != nil else {
            return nil
        }
        var tls: [String: Any] = ["enabled": true]
        if let sni = node.serverName, !sni.isEmpty {
            tls["server_name"] = sni
        }
        if node.allowInsecure {
            tls["insecure"] = true
        }
        if !node.alpn.isEmpty {
            tls["alpn"] = node.alpn
        }
        if let fp = node.fingerprint, !fp.isEmpty {
            tls["utls"] = [
                "enabled": true,
                "fingerprint": fp,
            ]
        }
        if let pbk = node.realityPublicKey, !pbk.isEmpty {
            var reality: [String: Any] = [
                "enabled": true,
                "public_key": pbk,
            ]
            if let sid = node.realityShortID, !sid.isEmpty {
                reality["short_id"] = sid
            }
            tls["reality"] = reality
            if tls["utls"] == nil {
                tls["utls"] = [
                    "enabled": true,
                    "fingerprint": "chrome",
                ]
            }
        }
        return tls
    }

    private static func buildTransport(for node: ServerNode) -> [String: Any]? {
        guard let net = node.network?.lowercased(), !net.isEmpty, net != "tcp", net != "raw" else {
            return nil
        }
        switch net {
        case "ws":
            var ws: [String: Any] = [
                "type": "ws",
                "path": node.path ?? "/",
            ]
            if let host = node.host, !host.isEmpty {
                ws["headers"] = ["Host": host]
            }
            return ws
        case "grpc":
            return [
                "type": "grpc",
                "service_name": node.serviceName ?? "",
            ]
        case "httpupgrade":
            var httpUpgrade: [String: Any] = [
                "type": "httpupgrade",
                "path": node.path ?? "/",
            ]
            if let host = node.host, !host.isEmpty {
                httpUpgrade["host"] = host
            }
            return httpUpgrade
        default:
            return nil
        }
    }
}
