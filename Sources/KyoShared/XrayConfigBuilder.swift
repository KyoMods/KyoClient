// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public enum XrayConfigError: LocalizedError {
    case unsupportedProtocol(String)
    case invalidJSON(String)
    case serializationFailed

    public var errorDescription: String? {
        switch self {
        case .unsupportedProtocol(let message):
            return message
        case .invalidJSON(let message):
            return "Некорректный JSON Xray: \(message)"
        case .serializationFailed:
            return "Не удалось сформировать конфигурацию Xray."
        }
    }
}

public enum XrayConfigBuilder {
    public static let tunFDEnvKey = "xray.tun.fd"
    private static let directDNSIP = "77.88.8.8"
    private static let privateCIDRs = [
        "127.0.0.0/8",
        "10.0.0.0/8",
        "172.16.0.0/12",
        "192.168.0.0/16",
        "169.254.0.0/16",
        "100.64.0.0/10",
        "224.0.0.0/4",
        "::1/128",
        "fc00::/7",
        "fe80::/10",
    ]
    private static let localRUDomains = [
        "domain:ru",
        "domain:su",
        "domain:xn--p1ai",
        "domain:local",
    ]
    private static let localRUDNSDomains = [
        "domain:ru",
        "domain:su",
        "domain:xn--p1ai",
        "domain:yandex",
        "domain:local",
    ]

    public static func dnsServerIP(for settings: TunnelSettings) -> String {
        if settings.routingMode == .direct {
            return directDNSIP
        }
        let configured = remoteDNSAddress(for: settings)
        if isIPAddress(configured) {
            return configured
        }
        return "1.1.1.1"
    }

    public static func buildConfig(
        for node: ServerNode,
        settings: TunnelSettings,
        tunFD: Int32? = nil,
        errorLogPath: String? = nil,
        preconvertedOutbound: [String: Any]? = nil
    ) throws -> String {
        if node.proto == .customJSON, let raw = node.rawConfigJSON {
            return try normalizeCustomConfig(raw, settings: settings, tunFD: tunFD, errorLogPath: errorLogPath)
        }
        if node.proto == .tuic && preconvertedOutbound == nil {
            throw XrayConfigError.unsupportedProtocol(
                "Ядро Xray не поддерживает протокол TUIC. Переключитесь на sing-box."
            )
        }

        let proxyOutbound: [String: Any]
        if var converted = preconvertedOutbound {
            converted["tag"] = "proxy"
            proxyOutbound = converted
        } else {
            proxyOutbound = buildOutbound(for: node, tag: "proxy")
        }

        let proxyHost = extractServerHost(from: proxyOutbound) ?? node.server
        let remoteDNS = remoteDNSAddress(for: settings)
        let dohHost = extractDoHHostname(from: remoteDNS)

        var log: [String: Any] = [
            "loglevel": settings.debugLogs ? "debug" : "warning",
            "access": "none",
        ]
        if let errorLogPath, !errorLogPath.isEmpty {
            log["error"] = errorLogPath
        }

        var dnsServers: [Any] = []
        if settings.routingMode == .rule && settings.bypassLocalRU {
            dnsServers.append([
                "address": directDNSIP,
                "domains": localRUDNSDomains,
                "skipFallback": true,
            ])
        }
        if settings.routingMode != .direct && !proxyHost.isEmpty && !isIPAddress(proxyHost) {
            dnsServers.append([
                "address": directDNSIP,
                "domains": ["full:\(proxyHost)"],
                "skipFallback": true,
            ])
        }
        if settings.routingMode != .direct, let dohHost, !dohHost.isEmpty, !isIPAddress(dohHost) {
            dnsServers.append([
                "address": directDNSIP,
                "domains": ["full:\(dohHost)"],
                "skipFallback": true,
            ])
        }
        dnsServers.append(settings.routingMode == .direct ? directDNSIP : remoteDNS)

        let dns: [String: Any] = [
            "tag": "dns-remote",
            "servers": dnsServers,
            "queryStrategy": settings.enableIPv6 ? "UseIP" : "UseIPv4",
        ]

        let tunInbound: [String: Any] = [
            "tag": "tun-in",
            "protocol": "tun",
            "settings": [
                "mtu": min(max(settings.mtu, 1280), 1500),
            ],
            "sniffing": [
                "enabled": settings.enableSniffing,
                "destOverride": ["http", "tls", "quic"],
                "routeOnly": true,
            ],
        ]

        let directOutbound: [String: Any] = [
            "tag": "direct",
            "protocol": "freedom",
        ]
        let dnsOutbound: [String: Any] = [
            "tag": "dns-out",
            "protocol": "dns",
        ]

        let outbounds: [[String: Any]] = settings.routingMode == .direct
            ? [directOutbound, proxyOutbound, dnsOutbound]
            : [proxyOutbound, directOutbound, dnsOutbound]

        var rules: [[String: Any]] = [
            [
                "type": "field",
                "inboundTag": ["tun-in"],
                "port": "53",
                "outboundTag": "dns-out",
            ],
            [
                "type": "field",
                "ip": ["\(directDNSIP)/32"],
                "port": "53",
                "outboundTag": "direct",
            ],
        ]
        if settings.routingMode != .direct && !proxyHost.isEmpty && !isIPAddress(proxyHost) {
            rules.append([
                "type": "field",
                "domain": ["full:\(proxyHost)"],
                "outboundTag": "direct",
            ])
        }
        if settings.routingMode != .direct, let dohHost, !dohHost.isEmpty, !isIPAddress(dohHost) {
            rules.append([
                "type": "field",
                "domain": ["full:\(dohHost)"],
                "outboundTag": "direct",
            ])
        }
        if settings.bypassLAN || settings.routingMode == .rule {
            rules.append([
                "type": "field",
                "ip": privateCIDRs,
                "outboundTag": "direct",
            ])
        }
        if settings.bypassLocalRU && settings.routingMode == .rule {
            rules.append([
                "type": "field",
                "domain": localRUDomains,
                "outboundTag": "direct",
            ])
        }
        rules.append([
            "type": "field",
            "inboundTag": ["dns-remote"],
            "outboundTag": settings.routingMode == .direct ? "direct" : "proxy",
        ])

        var config: [String: Any] = [
            "log": log,
            "dns": dns,
            "inbounds": [tunInbound],
            "outbounds": outbounds,
            "routing": [
                "domainStrategy": "AsIs",
                "rules": rules,
            ],
        ]

        if let tunFD, tunFD >= 0 {
            config["env"] = [tunFDEnvKey: "\(tunFD)"]
        }

        return try serializeJSON(config)
    }

    public static func injectingRuntimeOptions(
        into configJSON: String,
        tunFD: Int32?,
        errorLogPath: String?,
        overrideProxyOutbound: [String: Any]? = nil
    ) throws -> String {
        guard let data = configJSON.data(using: .utf8),
              var config = (try JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw XrayConfigError.invalidJSON("конфиг должен быть JSON-объектом")
        }

        if let tunFD, tunFD >= 0 {
            var env = config["env"] as? [String: String] ?? [:]
            env[tunFDEnvKey] = "\(tunFD)"
            config["env"] = env
        } else if var env = config["env"] as? [String: String] {
            env.removeValue(forKey: tunFDEnvKey)
            if env.isEmpty {
                config.removeValue(forKey: "env")
            } else {
                config["env"] = env
            }
        }

        if let errorLogPath, !errorLogPath.isEmpty {
            var log = config["log"] as? [String: Any] ?? [:]
            log["error"] = errorLogPath
            config["log"] = log
        }

        if var newOutbound = overrideProxyOutbound,
           var outbounds = config["outbounds"] as? [[String: Any]] {
            newOutbound["tag"] = "proxy"
            if let idx = outbounds.firstIndex(where: { ($0["tag"] as? String) == "proxy" }) {
                let previousHost = extractServerHost(from: outbounds[idx])
                outbounds[idx] = newOutbound
                config["outbounds"] = outbounds
                if let newHost = extractServerHost(from: newOutbound),
                   newHost != previousHost,
                   !newHost.isEmpty,
                   !isIPAddress(newHost) {
                    ensureBootstrapDomain(newHost, in: &config)
                }
            }
        }

        return try serializeJSON(config)
    }

    public static func extractFirstOutbound(from convertedJSON: String) -> [String: Any]? {
        guard let data = convertedJSON.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let outbounds = object["outbounds"] as? [[String: Any]],
              let first = outbounds.first else {
            return nil
        }
        return first
    }

    public static func isIPAddress(_ raw: String) -> Bool {
        let host = raw.trimmingCharacters(in: CharacterSet(charactersIn: "[] \t\r\n"))
        guard !host.isEmpty else { return false }
        var ipv4 = in_addr()
        if inet_pton(AF_INET, host, &ipv4) == 1 {
            return true
        }
        var ipv6 = in6_addr()
        if inet_pton(AF_INET6, host, &ipv6) == 1 {
            return true
        }
        return false
    }

    // MARK: - Private

    private static func normalizeCustomConfig(
        _ raw: String,
        settings: TunnelSettings,
        tunFD: Int32?,
        errorLogPath: String?
    ) throws -> String {
        guard let data = raw.data(using: .utf8),
              var dict = (try JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw XrayConfigError.invalidJSON("конфиг должен быть JSON-объектом")
        }

        var inbounds = dict["inbounds"] as? [[String: Any]] ?? []
        let hasTun = inbounds.contains { ($0["protocol"] as? String)?.lowercased() == "tun" }
        if !hasTun {
            inbounds.insert([
                "tag": "tun-in",
                "protocol": "tun",
                "settings": [
                    "mtu": min(max(settings.mtu, 1280), 1500),
                ],
                "sniffing": [
                    "enabled": settings.enableSniffing,
                    "destOverride": ["http", "tls", "quic"],
                    "routeOnly": true,
                ],
            ], at: 0)
            dict["inbounds"] = inbounds
        }

        if let tunFD, tunFD >= 0 {
            var env = dict["env"] as? [String: String] ?? [:]
            env[tunFDEnvKey] = "\(tunFD)"
            dict["env"] = env
        }

        if let errorLogPath, !errorLogPath.isEmpty {
            var log = dict["log"] as? [String: Any] ?? [:]
            if (log["error"] as? String)?.isEmpty ?? true {
                log["error"] = errorLogPath
            }
            dict["log"] = log
        }

        return try serializeJSON(dict)
    }

    private static func buildOutbound(for node: ServerNode, tag: String) -> [String: Any] {
        var outbound: [String: Any] = ["tag": tag]

        switch node.proto {
        case .vless:
            var settings: [String: Any] = [
                "address": node.server,
                "port": node.port,
                "id": node.uuid ?? "",
                "encryption": "none",
            ]
            if let flow = node.flow, !flow.isEmpty {
                settings["flow"] = flow
            }
            outbound["protocol"] = "vless"
            outbound["settings"] = settings
            if let stream = buildStreamSettings(for: node, isHysteria: false) {
                outbound["streamSettings"] = stream
            }

        case .vmess:
            outbound["protocol"] = "vmess"
            outbound["settings"] = [
                "address": node.server,
                "port": node.port,
                "id": node.uuid ?? "",
                "security": node.method ?? "auto",
            ]
            if let stream = buildStreamSettings(for: node, isHysteria: false) {
                outbound["streamSettings"] = stream
            }

        case .trojan:
            outbound["protocol"] = "trojan"
            outbound["settings"] = [
                "address": node.server,
                "port": node.port,
                "password": node.password ?? "",
            ]
            if let stream = buildStreamSettings(for: node, isHysteria: false) {
                outbound["streamSettings"] = stream
            }

        case .shadowsocks:
            outbound["protocol"] = "shadowsocks"
            outbound["settings"] = [
                "address": node.server,
                "port": node.port,
                "method": node.method ?? "aes-256-gcm",
                "password": node.password ?? "",
            ]

        case .hysteria2:
            outbound["protocol"] = "hysteria"
            outbound["settings"] = [
                "version": 2,
                "address": node.server,
                "port": node.port,
            ]
            var stream: [String: Any] = [
                "network": "hysteria",
                "security": "tls",
                "hysteriaSettings": [
                    "version": 2,
                    "auth": node.password ?? "",
                ],
            ]
            var tls: [String: Any] = [:]
            if let sni = node.serverName, !sni.isEmpty {
                tls["serverName"] = sni
            }
            if !node.alpn.isEmpty {
                tls["alpn"] = node.alpn
            }
            if let fp = node.fingerprint, !fp.isEmpty {
                tls["fingerprint"] = fp
            }
            if !tls.isEmpty {
                stream["tlsSettings"] = tls
            }
            var finalMask: [String: Any] = [:]
            if let obfsType = node.obfsType, obfsType.lowercased() == "salamander",
               let obfsPassword = node.obfsPassword, !obfsPassword.isEmpty {
                finalMask["udp"] = [
                    [
                        "type": "salamander",
                        "settings": ["password": obfsPassword],
                    ],
                ]
            }
            if let up = node.upMbps, let down = node.downMbps, up > 0 || down > 0 {
                var quicParams: [String: Any] = ["congestion": "brutal"]
                if up > 0 { quicParams["brutalUp"] = "\(up) mbps" }
                if down > 0 { quicParams["brutalDown"] = "\(down) mbps" }
                finalMask["quicParams"] = quicParams
            }
            if !finalMask.isEmpty {
                stream["finalmask"] = finalMask
            }
            outbound["streamSettings"] = stream

        case .tuic, .customJSON:
            outbound["protocol"] = "freedom"
        }

        return outbound
    }

    private static func buildStreamSettings(for node: ServerNode, isHysteria: Bool) -> [String: Any]? {
        if isHysteria { return nil }

        var stream: [String: Any] = [:]
        let rawNet = node.network?.lowercased() ?? "tcp"
        switch rawNet {
        case "", "tcp", "raw":
            stream["network"] = "raw"
        case "ws", "websocket":
            stream["network"] = "ws"
            var ws: [String: Any] = ["path": node.path ?? "/"]
            if let host = node.host, !host.isEmpty {
                ws["host"] = host
            }
            stream["wsSettings"] = ws
        case "grpc":
            stream["network"] = "grpc"
            stream["grpcSettings"] = [
                "serviceName": node.serviceName ?? "",
            ]
        case "httpupgrade":
            stream["network"] = "httpupgrade"
            var hu: [String: Any] = ["path": node.path ?? "/"]
            if let host = node.host, !host.isEmpty {
                hu["host"] = host
            }
            stream["httpupgradeSettings"] = hu
        case "xhttp", "splithttp":
            stream["network"] = "xhttp"
            var xhttp: [String: Any] = ["path": node.path ?? "/"]
            if let host = node.host, !host.isEmpty {
                xhttp["host"] = host
            }
            stream["xhttpSettings"] = xhttp
        default:
            stream["network"] = "raw"
        }

        if let pbk = node.realityPublicKey, !pbk.isEmpty {
            stream["security"] = "reality"
            var reality: [String: Any] = [
                "password": pbk,
                "fingerprint": (node.fingerprint?.isEmpty == false ? node.fingerprint! : "chrome"),
            ]
            if let sni = node.serverName, !sni.isEmpty {
                reality["serverName"] = sni
            }
            if let sid = node.realityShortID, !sid.isEmpty {
                reality["shortId"] = sid
            }
            stream["realitySettings"] = reality
        } else if node.tlsEnabled {
            stream["security"] = "tls"
            var tls: [String: Any] = [:]
            if let sni = node.serverName, !sni.isEmpty {
                tls["serverName"] = sni
            }
            if !node.alpn.isEmpty {
                tls["alpn"] = node.alpn
            }
            if let fp = node.fingerprint, !fp.isEmpty {
                tls["fingerprint"] = fp
            }
            if !tls.isEmpty {
                stream["tlsSettings"] = tls
            }
        } else {
            stream["security"] = "none"
        }

        return stream
    }

    private static func remoteDNSAddress(for settings: TunnelSettings) -> String {
        if settings.dnsPreset == .custom {
            let custom = settings.customDNSServer.trimmingCharacters(in: .whitespacesAndNewlines)
            return custom.isEmpty ? "1.1.1.1" : custom
        }
        return settings.dnsPreset.remoteServer
    }

    private static func extractDoHHostname(from address: String) -> String? {
        guard address.hasPrefix("https://") || address.hasPrefix("http://"),
              let url = URL(string: address) else {
            return nil
        }
        return url.host
    }

    private static func extractServerHost(from outbound: [String: Any]) -> String? {
        guard let settings = outbound["settings"] as? [String: Any] else { return nil }
        return settings["address"] as? String
    }

    private static func ensureBootstrapDomain(_ host: String, in config: inout [String: Any]) {
        let entry = "full:\(host)"
        if var dns = config["dns"] as? [String: Any],
           var servers = dns["servers"] as? [Any] {
            servers.insert([
                "address": directDNSIP,
                "domains": [entry],
                "skipFallback": true,
            ], at: 0)
            dns["servers"] = servers
            config["dns"] = dns
        }
        if var routing = config["routing"] as? [String: Any],
           var rules = routing["rules"] as? [[String: Any]] {
            rules.insert([
                "type": "field",
                "domain": [entry],
                "outboundTag": "direct",
            ], at: min(2, rules.count))
            routing["rules"] = rules
            config["routing"] = routing
        }
    }

    private static func serializeJSON(_ object: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        guard let text = String(data: data, encoding: .utf8) else {
            throw XrayConfigError.serializationFailed
        }
        return text
    }
}
