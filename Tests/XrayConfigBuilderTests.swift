// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

// swiftc Sources/KyoShared/VPNModels.swift Sources/KyoShared/XrayConfigBuilder.swift Tests/XrayConfigBuilderTests.swift -o /tmp/kyo-xray-tests && /tmp/kyo-xray-tests
import Foundation

@main
struct XrayConfigBuilderTests {
    static func parseJSON(_ raw: String) -> [String: Any] {
        let data = Data(raw.utf8)
        let obj = try! JSONSerialization.jsonObject(with: data)
        return obj as! [String: Any]
    }

    static func main() {
        precondition(XrayConfigBuilder.isIPAddress("1.1.1.1"))
        precondition(XrayConfigBuilder.isIPAddress("2001:db8::1"))
        precondition(XrayConfigBuilder.isIPAddress("[2001:db8::1]"))
        precondition(!XrayConfigBuilder.isIPAddress("node.example.com"))

        var settings = TunnelSettings(core: .xray, routingMode: .rule, dnsPreset: .cloudflare, bypassLAN: true, bypassLocalRU: true)
        precondition(XrayConfigBuilder.dnsServerIP(for: settings) == "1.1.1.1")
        settings.dnsPreset = .custom
        settings.customDNSServer = "https://dns.example/dns-query"
        precondition(XrayConfigBuilder.dnsServerIP(for: settings) == "1.1.1.1")
        settings.dnsPreset = .quad9
        precondition(XrayConfigBuilder.dnsServerIP(for: settings) == "9.9.9.9")

        // 1. VLESS Reality + hostname bootstrap + RU bypass + tunFD
        let vlessNode = ServerNode(
            name: "NL",
            proto: .vless,
            server: "nl.example.com",
            port: 443,
            uuid: "12345678-abcd-abcd-abcd-123456789abc",
            flow: "xtls-rprx-vision",
            tlsEnabled: true,
            serverName: "example.com",
            fingerprint: "chrome",
            realityPublicKey: "pubKey123",
            realityShortID: "abcd",
            network: "tcp"
        )
        let vlessRaw = try! XrayConfigBuilder.buildConfig(
            for: vlessNode,
            settings: settings,
            tunFD: 42,
            errorLogPath: "/tmp/xray-error.log"
        )
        let vless = parseJSON(vlessRaw)
        let env = vless["env"] as! [String: String]
        precondition(env["xray.tun.fd"] == "42")
        let log = vless["log"] as! [String: Any]
        precondition(log["error"] as? String == "/tmp/xray-error.log")
        let inbounds = vless["inbounds"] as! [[String: Any]]
        precondition(inbounds.count == 1 && inbounds[0]["protocol"] as? String == "tun")
        let outbounds = vless["outbounds"] as! [[String: Any]]
        precondition(outbounds[0]["tag"] as? String == "proxy")
        precondition(outbounds[0]["protocol"] as? String == "vless")
        let vlessSettings = outbounds[0]["settings"] as! [String: Any]
        precondition(vlessSettings["address"] as? String == "nl.example.com")
        precondition(vlessSettings["flow"] as? String == "xtls-rprx-vision")
        let vlessStream = outbounds[0]["streamSettings"] as! [String: Any]
        precondition(vlessStream["security"] as? String == "reality")
        let reality = vlessStream["realitySettings"] as! [String: Any]
        precondition(reality["password"] as? String == "pubKey123")
        precondition(reality["shortId"] as? String == "abcd")

        let routing = vless["routing"] as! [String: Any]
        let rules = routing["rules"] as! [[String: Any]]
        precondition(rules.contains { ($0["domain"] as? [String])?.contains("full:nl.example.com") == true })
        precondition(rules.contains { ($0["domain"] as? [String])?.contains("domain:ru") == true })
        precondition(rules.contains { ($0["inboundTag"] as? [String]) == ["tun-in"] && $0["outboundTag"] as? String == "dns-out" })
        precondition(rules.contains { ($0["inboundTag"] as? [String]) == ["dns-remote"] && $0["outboundTag"] as? String == "proxy" })

        // 2. Direct mode puts `direct` first and skips proxy DNS
        var directSettings = settings
        directSettings.routingMode = .direct
        let direct = parseJSON(try! XrayConfigBuilder.buildConfig(for: vlessNode, settings: directSettings))
        let directOutbounds = direct["outbounds"] as! [[String: Any]]
        precondition(directOutbounds[0]["tag"] as? String == "direct")
        precondition(XrayConfigBuilder.dnsServerIP(for: directSettings) == "77.88.8.8")

        // 3. Hysteria2 uses protocol=hysteria, network=hysteria, finalmask salamander
        let hy2Node = ServerNode(
            name: "HY2",
            proto: .hysteria2,
            server: "1.2.3.4",
            port: 443,
            password: "secret",
            tlsEnabled: true,
            serverName: "hy2.example.com",
            obfsType: "salamander",
            obfsPassword: "obfs-password"
        )
        let hy2 = parseJSON(try! XrayConfigBuilder.buildConfig(for: hy2Node, settings: settings))
        let hy2Out = (hy2["outbounds"] as! [[String: Any]])[0]
        precondition(hy2Out["protocol"] as? String == "hysteria")
        let hy2Stream = hy2Out["streamSettings"] as! [String: Any]
        precondition(hy2Stream["network"] as? String == "hysteria")
        let finalMask = hy2Stream["finalmask"] as! [String: Any]
        precondition(((finalMask["udp"] as? [[String: Any]])?.first?["type"] as? String) == "salamander")

        // 4. TUIC is rejected cleanly
        let tuicNode = ServerNode(name: "TUIC", proto: .tuic, server: "1.2.3.4", port: 443, uuid: "u", password: "p")
        do {
            _ = try XrayConfigBuilder.buildConfig(for: tuicNode, settings: settings)
            preconditionFailure("TUIC should fail on Xray")
        } catch {
            precondition(error.localizedDescription.contains("TUIC"))
        }

        // 5. customJSON gets tun inbound, env, and error log injected
        let customNode = ServerNode(
            name: "Custom",
            proto: .customJSON,
            server: "custom",
            port: 0,
            rawConfigJSON: #"{"outbounds":[{"protocol":"freedom","tag":"direct"}]}"#
        )
        let custom = parseJSON(try! XrayConfigBuilder.buildConfig(for: customNode, settings: settings, tunFD: 9, errorLogPath: "/tmp/c.log"))
        precondition((custom["inbounds"] as! [[String: Any]]).contains { $0["protocol"] as? String == "tun" })
        precondition((custom["env"] as! [String: String])["xray.tun.fd"] == "9")
        precondition((custom["log"] as! [String: Any])["error"] as? String == "/tmp/c.log")

        // 6. injectingRuntimeOptions strips tunFD when nil and overrides outbound + bootstrap rule
        let overrideOutbound: [String: Any] = [
            "protocol": "vless",
            "settings": ["address": "alt.example.org", "port": 443, "id": "abc"],
        ]
        let injected = parseJSON(try! XrayConfigBuilder.injectingRuntimeOptions(
            into: vlessRaw,
            tunFD: nil,
            errorLogPath: "/tmp/override.log",
            overrideProxyOutbound: overrideOutbound
        ))
        precondition(injected["env"] == nil)
        precondition((injected["log"] as! [String: Any])["error"] as? String == "/tmp/override.log")
        let injectedRules = (injected["routing"] as! [String: Any])["rules"] as! [[String: Any]]
        precondition(injectedRules.contains { ($0["domain"] as? [String])?.contains("full:alt.example.org") == true })

        print("XrayConfigBuilder tests passed")
    }
}
