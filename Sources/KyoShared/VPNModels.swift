// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import Foundation

public enum VPNCoreKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case singBox = "sing-box"
    case xray = "xray"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .singBox: return "sing-box"
        case .xray: return "Xray-core"
        }
    }

    public var shortName: String {
        switch self {
        case .singBox: return "Libbox"
        case .xray: return "LibXray"
        }
    }

    public var versionLabel: String {
        switch self {
        case .singBox: return "v1.14.11"
        case .xray: return "v26.12.22"
        }
    }

    public var isImplemented: Bool {
        switch self {
        case .singBox: return true
        case .xray: return true
        }
    }

    public var summary: String {
        switch self {
        case .singBox:
            return "VLESS, Reality, Hysteria2, TUIC, Trojan, VMess, Shadowsocks"
        case .xray:
            return "VLESS, Reality, XHTTP, Hysteria2, Trojan, VMess, Shadowsocks"
        }
    }
}

public enum ProxyProtocolKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case vless
    case vmess
    case trojan
    case shadowsocks
    case hysteria2
    case tuic
    case customJSON

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .vless: return "VLESS"
        case .vmess: return "VMess"
        case .trojan: return "Trojan"
        case .shadowsocks: return "Shadowsocks"
        case .hysteria2: return "Hysteria 2"
        case .tuic: return "TUIC"
        case .customJSON: return "JSON"
        }
    }

    public var badgeText: String {
        switch self {
        case .vless: return "VLESS"
        case .vmess: return "VMESS"
        case .trojan: return "TROJAN"
        case .shadowsocks: return "SS"
        case .hysteria2: return "HY2"
        case .tuic: return "TUIC"
        case .customJSON: return "JSON"
        }
    }
}

public enum RoutingMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case rule
    case global
    case direct

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .rule: return "Правила"
        case .global: return "Весь трафик"
        case .direct: return "Напрямую"
        }
    }

    public var subtitle: String {
        switch self {
        case .rule: return "Обход LAN и локальных доменов"
        case .global: return "Всё через выбранный сервер"
        case .direct: return "Туннель активен без проксирования"
        }
    }

    public var iconName: String {
        switch self {
        case .rule: return "arrow.triangle.branch"
        case .global: return "globe"
        case .direct: return "arrow.right"
        }
    }
}

public enum DNSPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case cloudflare
    case quad9
    case google
    case adguard
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cloudflare: return "Cloudflare"
        case .quad9: return "Quad9"
        case .google: return "Google"
        case .adguard: return "AdGuard"
        case .custom: return "Свой"
        }
    }

    public var remoteServer: String {
        switch self {
        case .cloudflare: return "1.1.1.1"
        case .quad9: return "9.9.9.9"
        case .google: return "8.8.8.8"
        case .adguard: return "94.140.14.14"
        case .custom: return "1.1.1.1"
        }
    }

    public var remotePath: String {
        switch self {
        case .cloudflare, .quad9, .google, .adguard, .custom:
            return "/dns-query"
        }
    }

    public var displayAddress: String {
        switch self {
        case .cloudflare: return "https://1.1.1.1/dns-query"
        case .quad9: return "https://9.9.9.9/dns-query"
        case .google: return "https://8.8.8.8/dns-query"
        case .adguard: return "https://94.140.14.14/dns-query"
        case .custom: return "DoH / UDP"
        }
    }
}

public struct ServerNode: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var proto: ProxyProtocolKind
    public var server: String
    public var port: Int
    public var regionHint: String?
    public var subscriptionID: UUID?
    public var latencyMs: Int?
    public var lastTestedAt: Date?
    public var originalURI: String?

    // Auth
    public var uuid: String?
    public var password: String?
    public var method: String?
    public var alterID: Int?
    public var flow: String?

    // TLS / Reality
    public var tlsEnabled: Bool
    public var serverName: String?
    public var allowInsecure: Bool
    public var fingerprint: String?
    public var alpn: [String]
    public var realityPublicKey: String?
    public var realityShortID: String?

    // Transport
    public var network: String?
    public var path: String?
    public var host: String?
    public var serviceName: String?

    // Hysteria2 / TUIC extras
    public var obfsType: String?
    public var obfsPassword: String?
    public var upMbps: Int?
    public var downMbps: Int?
    public var congestionControl: String?
    public var udpRelayMode: String?

    // Raw sing-box config JSON (when proto == .customJSON)
    public var rawConfigJSON: String?

    public init(
        id: UUID = UUID(),
        name: String,
        proto: ProxyProtocolKind,
        server: String,
        port: Int,
        regionHint: String? = nil,
        subscriptionID: UUID? = nil,
        latencyMs: Int? = nil,
        lastTestedAt: Date? = nil,
        originalURI: String? = nil,
        uuid: String? = nil,
        password: String? = nil,
        method: String? = nil,
        alterID: Int? = nil,
        flow: String? = nil,
        tlsEnabled: Bool = false,
        serverName: String? = nil,
        allowInsecure: Bool = false,
        fingerprint: String? = nil,
        alpn: [String] = [],
        realityPublicKey: String? = nil,
        realityShortID: String? = nil,
        network: String? = nil,
        path: String? = nil,
        host: String? = nil,
        serviceName: String? = nil,
        obfsType: String? = nil,
        obfsPassword: String? = nil,
        upMbps: Int? = nil,
        downMbps: Int? = nil,
        congestionControl: String? = nil,
        udpRelayMode: String? = nil,
        rawConfigJSON: String? = nil
    ) {
        self.id = id
        self.name = name
        self.proto = proto
        self.server = server
        self.port = port
        self.regionHint = regionHint
        self.subscriptionID = subscriptionID
        self.latencyMs = latencyMs
        self.lastTestedAt = lastTestedAt
        self.originalURI = originalURI
        self.uuid = uuid
        self.password = password
        self.method = method
        self.alterID = alterID
        self.flow = flow
        self.tlsEnabled = tlsEnabled
        self.serverName = serverName
        self.allowInsecure = allowInsecure
        self.fingerprint = fingerprint
        self.alpn = alpn
        self.realityPublicKey = realityPublicKey
        self.realityShortID = realityShortID
        self.network = network
        self.path = path
        self.host = host
        self.serviceName = serviceName
        self.obfsType = obfsType
        self.obfsPassword = obfsPassword
        self.upMbps = upMbps
        self.downMbps = downMbps
        self.congestionControl = congestionControl
        self.udpRelayMode = udpRelayMode
        self.rawConfigJSON = rawConfigJSON
    }

    public var endpointDescription: String {
        if proto == .customJSON {
            return "Пользовательский конфиг sing-box"
        }
        return "\(server):\(port)"
    }

    public var securityTag: String? {
        if let key = realityPublicKey, !key.isEmpty {
            return "Reality"
        }
        if tlsEnabled {
            return "TLS"
        }
        if proto == .hysteria2 || proto == .tuic {
            return "QUIC"
        }
        return nil
    }

    public var transportTag: String? {
        guard let network, !network.isEmpty, network.lowercased() != "tcp" else {
            return nil
        }
        return network.uppercased()
    }
}

public struct Subscription: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var urlString: String
    public var lastUpdated: Date?
    public var nodeCount: Int

    public init(
        id: UUID = UUID(),
        name: String,
        urlString: String,
        lastUpdated: Date? = nil,
        nodeCount: Int = 0
    ) {
        self.id = id
        self.name = name
        self.urlString = urlString
        self.lastUpdated = lastUpdated
        self.nodeCount = nodeCount
    }
}

public struct TunnelSettings: Codable, Equatable, Sendable {
    public var core: VPNCoreKind
    public var routingMode: RoutingMode
    public var dnsPreset: DNSPreset
    public var customDNSServer: String
    public var bypassLAN: Bool
    public var bypassLocalRU: Bool
    public var enableSniffing: Bool
    public var enableIPv6: Bool
    public var mtu: Int
    public var selectedNodeID: UUID?
    public var debugLogs: Bool

    public init(
        core: VPNCoreKind = .singBox,
        routingMode: RoutingMode = .rule,
        dnsPreset: DNSPreset = .cloudflare,
        customDNSServer: String = "1.1.1.1",
        bypassLAN: Bool = true,
        bypassLocalRU: Bool = false,
        enableSniffing: Bool = true,
        enableIPv6: Bool = false,
        mtu: Int = 1400,
        selectedNodeID: UUID? = nil,
        debugLogs: Bool = false
    ) {
        self.core = core
        self.routingMode = routingMode
        self.dnsPreset = dnsPreset
        self.customDNSServer = customDNSServer
        self.bypassLAN = bypassLAN
        self.bypassLocalRU = bypassLocalRU
        self.enableSniffing = enableSniffing
        self.enableIPv6 = enableIPv6
        self.mtu = mtu
        self.selectedNodeID = selectedNodeID
        self.debugLogs = debugLogs
    }
}

public enum TunnelConnectionState: String, Sendable, Equatable {
    case disconnected
    case connecting
    case connected
    case reasserting
    case disconnecting
    case invalid

    public var title: String {
        switch self {
        case .disconnected: return "Отключён"
        case .connecting: return "Подключение…"
        case .connected: return "Подключён"
        case .reasserting: return "Переподключение…"
        case .disconnecting: return "Отключение…"
        case .invalid: return "Не настроен"
        }
    }

    public var isBusy: Bool {
        self == .connecting || self == .disconnecting || self == .reasserting
    }

    public var isActive: Bool {
        self == .connected || self == .reasserting
    }
}

public struct TrafficSnapshot: Codable, Equatable, Sendable {
    public var uplinkRate: Int64
    public var downlinkRate: Int64
    public var uplinkTotal: Int64
    public var downlinkTotal: Int64
    public var memoryBytes: Int64
    public var connectionsIn: Int32
    public var connectionsOut: Int32
    public var goroutines: Int32
    public var uptimeSeconds: Int64
    public var coreName: String
    public var coreVersion: String
    public var lastError: String?
    public var timestamp: Date

    public static let empty = TrafficSnapshot(
        uplinkRate: 0,
        downlinkRate: 0,
        uplinkTotal: 0,
        downlinkTotal: 0,
        memoryBytes: 0,
        connectionsIn: 0,
        connectionsOut: 0,
        goroutines: 0,
        uptimeSeconds: 0,
        coreName: "sing-box",
        coreVersion: "v1.14.11",
        lastError: nil,
        timestamp: Date()
    )

    public init(
        uplinkRate: Int64,
        downlinkRate: Int64,
        uplinkTotal: Int64,
        downlinkTotal: Int64,
        memoryBytes: Int64,
        connectionsIn: Int32,
        connectionsOut: Int32,
        goroutines: Int32,
        uptimeSeconds: Int64,
        coreName: String,
        coreVersion: String,
        lastError: String?,
        timestamp: Date
    ) {
        self.uplinkRate = uplinkRate
        self.downlinkRate = downlinkRate
        self.uplinkTotal = uplinkTotal
        self.downlinkTotal = downlinkTotal
        self.memoryBytes = memoryBytes
        self.connectionsIn = connectionsIn
        self.connectionsOut = connectionsOut
        self.goroutines = goroutines
        self.uptimeSeconds = uptimeSeconds
        self.coreName = coreName
        self.coreVersion = coreVersion
        self.lastError = lastError
        self.timestamp = timestamp
    }
}

public struct TunnelLogEntry: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var timestamp: Date
    public var level: String
    public var message: String

    public init(id: UUID = UUID(), timestamp: Date = Date(), level: String, message: String) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.message = message
    }
}

public enum TunnelIPCCommand: String, Codable, Sendable {
    case stats
    case logs
    case clearLogs
    case reload
    case checkConfig
    case version
}

public struct TunnelIPCRequest: Codable, Sendable {
    public var command: TunnelIPCCommand
    public var configJSON: String?
    public var shareURI: String?

    public init(command: TunnelIPCCommand, configJSON: String? = nil, shareURI: String? = nil) {
        self.command = command
        self.configJSON = configJSON
        self.shareURI = shareURI
    }
}

public struct TunnelIPCResponse: Codable, Sendable {
    public var ok: Bool
    public var message: String?
    public var version: String?
    public var stats: TrafficSnapshot?
    public var logs: [TunnelLogEntry]?

    public init(
        ok: Bool,
        message: String? = nil,
        version: String? = nil,
        stats: TrafficSnapshot? = nil,
        logs: [TunnelLogEntry]? = nil
    ) {
        self.ok = ok
        self.message = message
        self.version = version
        self.stats = stats
        self.logs = logs
    }
}

public enum ByteFormat {
    public static func rate(_ bytesPerSecond: Int64) -> String {
        "\(bytes(bytesPerSecond))/с"
    }

    public static func bytes(_ count: Int64) -> String {
        let value = Double(max(0, count))
        if value < 1024 {
            return "\(Int(value)) Б"
        } else if value < 1024 * 1024 {
            return String(format: "%.1f КБ", value / 1024)
        } else if value < 1024 * 1024 * 1024 {
            return String(format: "%.2f МБ", value / (1024 * 1024))
        } else {
            return String(format: "%.2f ГБ", value / (1024 * 1024 * 1024))
        }
    }

    public static func duration(_ seconds: Int64) -> String {
        let s = max(0, seconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, sec)
        }
        return String(format: "%02d:%02d", m, sec)
    }
}
