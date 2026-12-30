// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import Foundation

public enum ShareLinkParserError: LocalizedError, Sendable {
    case emptyInput
    case unsupportedFormat
    case invalidURL(String)
    case missingHostOrPort(String)
    case invalidJSON(String)

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Поле ввода пустое."
        case .unsupportedFormat:
            return "Не удалось распознать ссылку или конфиг. Поддерживаются vless://, vmess://, trojan://, ss://, hysteria2://, hy2://, tuic:// и JSON sing-box."
        case .invalidURL(let reason):
            return "Некорректный формат ссылки: \(reason)"
        case .missingHostOrPort(let scheme):
            return "В ссылке \(scheme) отсутствует адрес или порт сервера."
        case .invalidJSON(let reason):
            return "Ошибка JSON: \(reason)"
        }
    }
}

public enum ShareLinkParser {
    public static func parseMany(_ rawInput: String, subscriptionID: UUID? = nil) throws -> [ServerNode] {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ShareLinkParserError.emptyInput
        }

        // Raw sing-box JSON object
        if trimmed.hasPrefix("{") {
            let node = try parseCustomJSON(trimmed, subscriptionID: subscriptionID)
            return [node]
        }

        // Try direct line-by-line parsing first
        let lines = splitLines(trimmed)
        let directNodes = lines.compactMap { line -> ServerNode? in
            try? parseSingle(line, subscriptionID: subscriptionID)
        }
        if !directNodes.isEmpty {
            return directNodes
        }

        // Try base64-decoded subscription payload
        if let decoded = decodeBase64String(trimmed) {
            let decodedLines = splitLines(decoded)
            let nodes = decodedLines.compactMap { line -> ServerNode? in
                try? parseSingle(line, subscriptionID: subscriptionID)
            }
            if !nodes.isEmpty {
                return nodes
            }
        }

        // If a single line was given, surface its exact error
        if lines.count == 1 {
            return [try parseSingle(lines[0], subscriptionID: subscriptionID)]
        }

        throw ShareLinkParserError.unsupportedFormat
    }

    public static func parseSingle(_ rawLine: String, subscriptionID: UUID? = nil) throws -> ServerNode {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else {
            throw ShareLinkParserError.emptyInput
        }

        if line.hasPrefix("{") {
            return try parseCustomJSON(line, subscriptionID: subscriptionID)
        }

        let lower = line.lowercased()
        if lower.hasPrefix("vless://") {
            return try parseVLESS(line, subscriptionID: subscriptionID)
        } else if lower.hasPrefix("vmess://") {
            return try parseVMess(line, subscriptionID: subscriptionID)
        } else if lower.hasPrefix("trojan://") {
            return try parseTrojan(line, subscriptionID: subscriptionID)
        } else if lower.hasPrefix("ss://") {
            return try parseShadowsocks(line, subscriptionID: subscriptionID)
        } else if lower.hasPrefix("hysteria2://") || lower.hasPrefix("hy2://") {
            return try parseHysteria2(line, subscriptionID: subscriptionID)
        } else if lower.hasPrefix("tuic://") {
            return try parseTUIC(line, subscriptionID: subscriptionID)
        } else if lower.hasPrefix("sing-box://") {
            throw ShareLinkParserError.unsupportedFormat
        }
        throw ShareLinkParserError.unsupportedFormat
    }

    // MARK: - VLESS

    private static func parseVLESS(_ uri: String, subscriptionID: UUID?) throws -> ServerNode {
        guard let components = URLComponents(string: uri),
              let host = components.host, !host.isEmpty,
              let port = components.port, port > 0 else {
            throw ShareLinkParserError.missingHostOrPort("vless://")
        }
        let params = queryDictionary(components)
        let security = (params["security"] ?? "").lowercased()
        let isReality = security == "reality" || !(params["pbk"] ?? "").isEmpty
        let isTLS = security == "tls" || isReality
        let remark = decodedFragment(components) ?? "\(host):\(port)"
        let rawUUID = components.user?.removingPercentEncoding ?? components.user ?? ""

        return ServerNode(
            name: remark,
            proto: .vless,
            server: host,
            port: port,
            subscriptionID: subscriptionID,
            originalURI: uri,
            uuid: rawUUID,
            flow: nonEmpty(params["flow"]),
            tlsEnabled: isTLS,
            serverName: nonEmpty(params["sni"]) ?? nonEmpty(params["peer"]) ?? (isTLS ? host : nil),
            allowInsecure: boolParam(params["allowinsecure"] ?? params["insecure"]),
            fingerprint: nonEmpty(params["fp"]),
            alpn: splitCSV(params["alpn"]),
            realityPublicKey: nonEmpty(params["pbk"]),
            realityShortID: nonEmpty(params["sid"]),
            network: nonEmpty(params["type"])?.lowercased() ?? "tcp",
            path: nonEmpty(params["path"])?.removingPercentEncoding ?? nonEmpty(params["path"]),
            host: nonEmpty(params["host"])?.removingPercentEncoding ?? nonEmpty(params["host"]),
            serviceName: nonEmpty(params["servicename"]) ?? nonEmpty(params["serviceName"])
        )
    }

    // MARK: - VMess

    private static func parseVMess(_ uri: String, subscriptionID: UUID?) throws -> ServerNode {
        let payload = String(uri.dropFirst("vmess://".count))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let decoded = decodeBase64Data(payload),
              let json = (try? JSONSerialization.jsonObject(with: decoded)) as? [String: Any] else {
            throw ShareLinkParserError.invalidURL("не удалось декодировать VMess base64 JSON")
        }
        guard let host = json["add"] as? String, !host.isEmpty else {
            throw ShareLinkParserError.missingHostOrPort("vmess://")
        }
        let port = intValue(json["port"]) ?? 443
        let uuid = json["id"] as? String ?? ""
        let alterID = intValue(json["aid"]) ?? 0
        let name = nonEmpty(json["ps"] as? String) ?? "\(host):\(port)"
        let tls = (json["tls"] as? String ?? "").lowercased() == "tls"
        let net = nonEmpty(json["net"] as? String)?.lowercased() ?? "tcp"
        let sni = nonEmpty(json["sni"] as? String) ?? nonEmpty(json["host"] as? String) ?? (tls ? host : nil)

        return ServerNode(
            name: name,
            proto: .vmess,
            server: host,
            port: port,
            subscriptionID: subscriptionID,
            originalURI: uri,
            uuid: uuid,
            method: nonEmpty(json["scy"] as? String) ?? "auto",
            alterID: alterID,
            tlsEnabled: tls,
            serverName: sni,
            allowInsecure: boolParam(json["allowinsecure"] as? String),
            fingerprint: nonEmpty(json["fp"] as? String),
            alpn: splitCSV(json["alpn"] as? String),
            network: net,
            path: nonEmpty(json["path"] as? String),
            host: nonEmpty(json["host"] as? String),
            serviceName: net == "grpc" ? nonEmpty(json["path"] as? String) : nil
        )
    }

    // MARK: - Trojan

    private static func parseTrojan(_ uri: String, subscriptionID: UUID?) throws -> ServerNode {
        guard let components = URLComponents(string: uri),
              let host = components.host, !host.isEmpty,
              let port = components.port, port > 0 else {
            throw ShareLinkParserError.missingHostOrPort("trojan://")
        }
        let params = queryDictionary(components)
        let security = (params["security"] ?? "tls").lowercased()
        let isTLS = security != "none"
        let remark = decodedFragment(components) ?? "\(host):\(port)"
        let password = components.user?.removingPercentEncoding ?? components.user ?? ""

        return ServerNode(
            name: remark,
            proto: .trojan,
            server: host,
            port: port,
            subscriptionID: subscriptionID,
            originalURI: uri,
            password: password,
            tlsEnabled: isTLS,
            serverName: nonEmpty(params["sni"]) ?? nonEmpty(params["peer"]) ?? (isTLS ? host : nil),
            allowInsecure: boolParam(params["allowinsecure"] ?? params["insecure"]),
            fingerprint: nonEmpty(params["fp"]),
            alpn: splitCSV(params["alpn"]),
            network: nonEmpty(params["type"])?.lowercased() ?? "tcp",
            path: nonEmpty(params["path"])?.removingPercentEncoding ?? nonEmpty(params["path"]),
            host: nonEmpty(params["host"])?.removingPercentEncoding ?? nonEmpty(params["host"]),
            serviceName: nonEmpty(params["servicename"])
        )
    }

    // MARK: - Shadowsocks

    private static func parseShadowsocks(_ uri: String, subscriptionID: UUID?) throws -> ServerNode {
        let withoutScheme = String(uri.dropFirst("ss://".count))
        let hashParts = withoutScheme.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let mainPart = String(hashParts[0])
        let fragment = hashParts.count > 1 ? String(hashParts[1]).removingPercentEncoding ?? String(hashParts[1]) : nil
        let withoutQuery = mainPart.split(separator: "?", maxSplits: 1).first.map(String.init) ?? mainPart

        var method = ""
        var password = ""
        var host = ""
        var port = 0

        if let atIndex = withoutQuery.lastIndex(of: "@") {
            let userPart = String(withoutQuery[..<atIndex])
            let hostPart = String(withoutQuery[withoutQuery.index(after: atIndex)...])
            let decodedUser = decodeBase64String(userPart) ?? userPart.removingPercentEncoding ?? userPart
            let credParts = decodedUser.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard credParts.count == 2 else {
                throw ShareLinkParserError.invalidURL("неверный формат Shadowsocks method:password")
            }
            method = String(credParts[0])
            password = String(credParts[1])
            let parsedHostPort = try parseHostPort(hostPart)
            host = parsedHostPort.host
            port = parsedHostPort.port
        } else {
            guard let decoded = decodeBase64String(withoutQuery),
                  let atIndex = decoded.lastIndex(of: "@") else {
                throw ShareLinkParserError.invalidURL("неверный формат ss://")
            }
            let credPart = String(decoded[..<atIndex])
            let hostPart = String(decoded[decoded.index(after: atIndex)...])
            let credParts = credPart.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard credParts.count == 2 else {
                throw ShareLinkParserError.invalidURL("неверный формат Shadowsocks credentials")
            }
            method = String(credParts[0])
            password = String(credParts[1])
            let parsedHostPort = try parseHostPort(hostPart)
            host = parsedHostPort.host
            port = parsedHostPort.port
        }

        return ServerNode(
            name: nonEmpty(fragment) ?? "\(host):\(port)",
            proto: .shadowsocks,
            server: host,
            port: port,
            subscriptionID: subscriptionID,
            originalURI: uri,
            password: password,
            method: method
        )
    }

    // MARK: - Hysteria 2

    private static func parseHysteria2(_ uri: String, subscriptionID: UUID?) throws -> ServerNode {
        let normalized: String
        if uri.lowercased().hasPrefix("hy2://") {
            normalized = "hysteria2://" + uri.dropFirst("hy2://".count)
        } else {
            normalized = uri
        }
        guard let components = URLComponents(string: normalized),
              let host = components.host, !host.isEmpty else {
            throw ShareLinkParserError.missingHostOrPort("hysteria2://")
        }
        let port = components.port ?? 443
        let params = queryDictionary(components)
        let password = components.user?.removingPercentEncoding ?? components.user ?? ""
        let remark = decodedFragment(components) ?? "\(host):\(port)"

        return ServerNode(
            name: remark,
            proto: .hysteria2,
            server: host,
            port: port,
            subscriptionID: subscriptionID,
            originalURI: uri,
            password: password,
            tlsEnabled: true,
            serverName: nonEmpty(params["sni"]) ?? host,
            allowInsecure: boolParam(params["insecure"] ?? params["allowinsecure"]),
            alpn: splitCSV(params["alpn"]),
            obfsType: nonEmpty(params["obfs"]),
            obfsPassword: nonEmpty(params["obfs-password"]),
            upMbps: intValue(params["upmbps"]),
            downMbps: intValue(params["downmbps"])
        )
    }

    // MARK: - TUIC

    private static func parseTUIC(_ uri: String, subscriptionID: UUID?) throws -> ServerNode {
        guard let components = URLComponents(string: uri),
              let host = components.host, !host.isEmpty else {
            throw ShareLinkParserError.missingHostOrPort("tuic://")
        }
        let port = components.port ?? 443
        let params = queryDictionary(components)
        let remark = decodedFragment(components) ?? "\(host):\(port)"
        let uuid = components.user?.removingPercentEncoding ?? components.user ?? ""
        let password = components.password?.removingPercentEncoding ?? components.password ?? ""

        return ServerNode(
            name: remark,
            proto: .tuic,
            server: host,
            port: port,
            subscriptionID: subscriptionID,
            originalURI: uri,
            uuid: uuid,
            password: password,
            tlsEnabled: true,
            serverName: nonEmpty(params["sni"]) ?? host,
            allowInsecure: boolParam(params["allow_insecure"] ?? params["insecure"]),
            alpn: splitCSV(params["alpn"]),
            congestionControl: nonEmpty(params["congestion_control"]) ?? "bbr",
            udpRelayMode: nonEmpty(params["udp_relay_mode"]) ?? "native"
        )
    }

    // MARK: - Custom JSON

    private static func parseCustomJSON(_ jsonText: String, subscriptionID: UUID?) throws -> ServerNode {
        guard let data = jsonText.data(using: .utf8) else {
            throw ShareLinkParserError.invalidJSON("неверная кодировка UTF-8")
        }
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw ShareLinkParserError.invalidJSON(error.localizedDescription)
        }
        guard let dict = object as? [String: Any] else {
            throw ShareLinkParserError.invalidJSON("ожидался JSON-объект")
        }
        var label = "Свой конфиг"
        if let outbounds = dict["outbounds"] as? [[String: Any]],
           let first = outbounds.first(where: {
               let type = ($0["type"] as? String ?? "").lowercased()
               return type != "direct" && type != "block" && type != "dns"
           }) {
            if let server = first["server"] as? String, !server.isEmpty {
                label = server
            } else if let tag = first["tag"] as? String, !tag.isEmpty {
                label = tag
            }
        }
        return ServerNode(
            name: label,
            proto: .customJSON,
            server: label,
            port: 0,
            subscriptionID: subscriptionID,
            rawConfigJSON: jsonText
        )
    }

    // MARK: - Helpers

    private static func splitLines(_ text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    private static func queryDictionary(_ components: URLComponents) -> [String: String] {
        var dict: [String: String] = [:]
        for item in components.queryItems ?? [] {
            dict[item.name.lowercased()] = item.value ?? ""
        }
        return dict
    }

    private static func decodedFragment(_ components: URLComponents) -> String? {
        guard let raw = components.fragment, !raw.isEmpty else { return nil }
        let decoded = raw.removingPercentEncoding ?? raw
        return decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : decoded
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func boolParam(_ value: String?) -> Bool {
        guard let v = value?.lowercased() else { return false }
        return v == "1" || v == "true" || v == "yes"
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let s = value as? String { return Int(s) }
        return nil
    }

    private static func splitCSV(_ value: String?) -> [String] {
        guard let value, !value.isEmpty else { return [] }
        return value
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func parseHostPort(_ raw: String) throws -> (host: String, port: Int) {
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        if trimmed.hasPrefix("["), let close = trimmed.firstIndex(of: "]") {
            let host = String(trimmed[trimmed.index(after: trimmed.startIndex)..<close])
            let remainder = trimmed[trimmed.index(after: close)...]
            guard remainder.hasPrefix(":"), let port = Int(remainder.dropFirst()) else {
                throw ShareLinkParserError.missingHostOrPort("ss://")
            }
            return (host, port)
        }
        guard let colon = trimmed.lastIndex(of: ":"),
              let port = Int(trimmed[trimmed.index(after: colon)...]) else {
            throw ShareLinkParserError.missingHostOrPort("ss://")
        }
        let host = String(trimmed[..<colon])
        guard !host.isEmpty else {
            throw ShareLinkParserError.missingHostOrPort("ss://")
        }
        return (host, port)
    }

    private static func decodeBase64Data(_ input: String) -> Data? {
        var s = input
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = s.count % 4
        if remainder > 0 {
            s += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: s, options: .ignoreUnknownCharacters)
    }

    private static func decodeBase64String(_ input: String) -> String? {
        guard let data = decodeBase64Data(input) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
