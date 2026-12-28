import Darwin
import Foundation
import KyoShared
import NetworkExtension

@objc(KyoXrayPacketTunnelProvider)
public final class XrayPacketTunnelProvider: NEPacketTunnelProvider {
    private let stateLock = NSLock()
    private let serviceQueue = DispatchQueue(label: "app.kyoclient.xray-tunnel.service")
    private var startedAt: Date?
    private var activeConfigJSON: String?
    private var activeShareURI: String?
    private var activeTunFD: Int32 = -1
    private var activeSettings: TunnelSettings = TunnelSettings(core: .xray)
    private var lastError: String?
    private var logEntries: [TunnelLogEntry] = []
    private let maxLogs = 200

    private var errorLogURL: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("xray-error.log")
    }

    override public func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        serviceQueue.async { [weak self] in
            guard let self else {
                completionHandler(nil)
                return
            }
            do {
                try self.startXray(options: options)
                completionHandler(nil)
            } catch {
                self.appendLog(level: "error", message: "Start failed: \(error.localizedDescription)")
                self.stateLock.withLock { self.lastError = error.localizedDescription }
                self.teardownCore()
                completionHandler(error)
            }
        }
    }

    override public func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        serviceQueue.async { [weak self] in
            self?.appendLog(level: "info", message: "Stopping Xray tunnel (reason: \(reason.rawValue))")
            self?.teardownCore()
            completionHandler()
        }
    }

    override public func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        guard let request = try? JSONDecoder().decode(TunnelIPCRequest.self, from: messageData) else {
            sendResponse(TunnelIPCResponse(ok: false, message: "Invalid IPC request"), to: completionHandler)
            return
        }

        switch request.command {
        case .stats:
            let version = LibXrayBridge.xrayVersion()
            let snapshot = currentStatsSnapshot(version: version)
            sendResponse(TunnelIPCResponse(ok: true, version: version, stats: snapshot), to: completionHandler)

        case .logs:
            let logs = combinedLogs()
            sendResponse(TunnelIPCResponse(ok: true, version: LibXrayBridge.xrayVersion(), logs: logs), to: completionHandler)

        case .clearLogs:
            stateLock.withLock { logEntries.removeAll() }
            try? Data().write(to: errorLogURL, options: .atomic)
            sendResponse(TunnelIPCResponse(ok: true, message: "Logs cleared"), to: completionHandler)

        case .version:
            sendResponse(TunnelIPCResponse(ok: true, version: LibXrayBridge.xrayVersion()), to: completionHandler)

        case .checkConfig:
            guard let config = request.configJSON, !config.isEmpty else {
                sendResponse(TunnelIPCResponse(ok: false, message: "Empty config"), to: completionHandler)
                return
            }
            if LibXrayBridge.isRunning() {
                guard let data = config.data(using: .utf8),
                      (try? JSONSerialization.jsonObject(with: data)) is [String: Any] else {
                    sendResponse(TunnelIPCResponse(ok: false, message: "Invalid JSON config"), to: completionHandler)
                    return
                }
                sendResponse(TunnelIPCResponse(ok: true, message: "JSON valid", version: LibXrayBridge.xrayVersion()), to: completionHandler)
                return
            }
            do {
                try LibXrayBridge.testXray(configJSON: config)
                sendResponse(TunnelIPCResponse(ok: true, version: LibXrayBridge.xrayVersion()), to: completionHandler)
            } catch {
                sendResponse(TunnelIPCResponse(ok: false, message: error.localizedDescription, version: LibXrayBridge.xrayVersion()), to: completionHandler)
            }

        case .reload:
            guard let config = request.configJSON, !config.isEmpty else {
                sendResponse(TunnelIPCResponse(ok: false, message: "Empty config"), to: completionHandler)
                return
            }
            serviceQueue.async { [weak self] in
                guard let self else { return }
                do {
                    try self.reload(configJSON: config, shareURI: request.shareURI)
                    self.sendResponse(TunnelIPCResponse(ok: true, message: "Reloaded", version: LibXrayBridge.xrayVersion()), to: completionHandler)
                } catch {
                    self.appendLog(level: "error", message: "Reload failed: \(error.localizedDescription)")
                    self.sendResponse(TunnelIPCResponse(ok: false, message: error.localizedDescription), to: completionHandler)
                }
            }
        }
    }

    // MARK: - Core Lifecycle

    private func startXray(options: [String: NSObject]?) throws {
        let baseConfig = try resolveConfig(from: options)
        let settings = resolveSettings(from: options)
        let shareURI = resolveShareURI(from: options)
        let logPath = errorLogURL.path
        try? Data().write(to: errorLogURL, options: .atomic)

        let convertedOutbound = resolveOutbound(from: shareURI)
        let preflightJSON = try XrayConfigBuilder.injectingRuntimeOptions(
            into: baseConfig,
            tunFD: nil,
            errorLogPath: logPath,
            overrideProxyOutbound: convertedOutbound
        )

        if LibXrayBridge.isRunning() {
            try? LibXrayBridge.stopXray()
        }
        try LibXrayBridge.testXray(configJSON: preflightJSON)

        let networkSettings = makeNetworkSettings(for: settings)
        try setNetworkSettingsSync(networkSettings)

        guard let tunFD = packetFlow.value(forKeyPath: "socket.fileDescriptor") as? Int32, tunFD >= 0 else {
            throw makeError("Не удалось получить файловый дескриптор TUN для Xray.")
        }

        let runtimeJSON = try XrayConfigBuilder.injectingRuntimeOptions(
            into: baseConfig,
            tunFD: tunFD,
            errorLogPath: logPath,
            overrideProxyOutbound: convertedOutbound
        )
        setenv(XrayConfigBuilder.tunFDEnvKey, "\(tunFD)", 1)
        try LibXrayBridge.runXray(configJSON: runtimeJSON)

        stateLock.withLock {
            self.activeConfigJSON = baseConfig
            self.activeShareURI = shareURI
            self.activeTunFD = tunFD
            self.activeSettings = settings
            self.startedAt = Date()
            self.lastError = nil
        }

        appendLog(level: "info", message: "Xray-core \(LibXrayBridge.xrayVersion()) started")
    }

    private func reload(configJSON: String, shareURI: String?) throws {
        let resolvedURI = shareURI ?? stateLock.withLock { activeShareURI }
        let tunFD = (packetFlow.value(forKeyPath: "socket.fileDescriptor") as? Int32) ?? stateLock.withLock { activeTunFD }
        guard tunFD >= 0 else {
            throw makeError("TUN дескриптор недоступен для перезапуска Xray.")
        }

        let convertedOutbound = resolveOutbound(from: resolvedURI)
        let logPath = errorLogURL.path

        try? LibXrayBridge.stopXray()

        let preflightJSON = try XrayConfigBuilder.injectingRuntimeOptions(
            into: configJSON,
            tunFD: nil,
            errorLogPath: logPath,
            overrideProxyOutbound: convertedOutbound
        )
        try LibXrayBridge.testXray(configJSON: preflightJSON)

        let runtimeJSON = try XrayConfigBuilder.injectingRuntimeOptions(
            into: configJSON,
            tunFD: tunFD,
            errorLogPath: logPath,
            overrideProxyOutbound: convertedOutbound
        )
        setenv(XrayConfigBuilder.tunFDEnvKey, "\(tunFD)", 1)
        try LibXrayBridge.runXray(configJSON: runtimeJSON)

        try? SharedStorage.writeActiveConfig(configJSON)
        stateLock.withLock {
            self.activeConfigJSON = configJSON
            self.activeShareURI = resolvedURI
            self.activeTunFD = tunFD
            self.lastError = nil
        }
        appendLog(level: "info", message: "Xray configuration reloaded")
    }

    private func teardownCore() {
        try? LibXrayBridge.stopXray()
        unsetenv(XrayConfigBuilder.tunFDEnvKey)
        stateLock.withLock {
            startedAt = nil
            activeTunFD = -1
        }
    }

    private func makeNetworkSettings(for settings: TunnelSettings) -> NEPacketTunnelNetworkSettings {
        let netSettings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        netSettings.mtu = NSNumber(value: min(max(settings.mtu, 1280), 1500))

        let dnsIP = XrayConfigBuilder.dnsServerIP(for: settings)
        let dnsSettings = NEDNSSettings(servers: [dnsIP])
        dnsSettings.matchDomains = [""]
        netSettings.dnsSettings = dnsSettings

        let ipv4 = NEIPv4Settings(addresses: ["172.19.0.1"], subnetMasks: ["255.255.255.252"])
        ipv4.includedRoutes = [NEIPv4Route.default()]
        netSettings.ipv4Settings = ipv4

        if settings.enableIPv6 {
            let ipv6 = NEIPv6Settings(addresses: ["fdfe:dcba:9876::1"], networkPrefixLengths: [126])
            ipv6.includedRoutes = [NEIPv6Route.default()]
            netSettings.ipv6Settings = ipv6
        }

        return netSettings
    }

    private func resolveConfig(from options: [String: NSObject]?) throws -> String {
        if let fromOptions = options?["configContent"] as? String, !fromOptions.isEmpty {
            try? SharedStorage.writeActiveConfig(fromOptions)
            return fromOptions
        }
        if let fromProtocol = (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration?["configContent"] as? String,
           !fromProtocol.isEmpty {
            try? SharedStorage.writeActiveConfig(fromProtocol)
            return fromProtocol
        }
        if let saved = SharedStorage.readActiveConfig(), !saved.isEmpty {
            return saved
        }
        throw makeError("Отсутствует конфигурация Xray.")
    }

    private func resolveShareURI(from options: [String: NSObject]?) -> String? {
        if let raw = options?["shareURI"] as? String, !raw.isEmpty {
            return raw
        }
        if let raw = (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration?["shareURI"] as? String,
           !raw.isEmpty {
            return raw
        }
        return nil
    }

    private func resolveSettings(from options: [String: NSObject]?) -> TunnelSettings {
        let rawJSON = (options?["settingsJSON"] as? String)
            ?? (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration?["settingsJSON"] as? String
        if let rawJSON,
           let data = rawJSON.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(TunnelSettings.self, from: data) {
            return decoded
        }
        return SharedStorage.loadState().settings
    }

    private func resolveOutbound(from shareURI: String?) -> [String: Any]? {
        guard let shareURI, !shareURI.isEmpty else { return nil }
        let trimmed = shareURI.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.hasPrefix("tuic://") else { return nil }
        do {
            let converted = try LibXrayBridge.convertShareLink(trimmed)
            return XrayConfigBuilder.extractFirstOutbound(from: converted)
        } catch {
            appendLog(level: "warn", message: "LibXray share link conversion fallback: \(error.localizedDescription)")
            return nil
        }
    }

    private func setNetworkSettingsSync(_ settings: NEPacketTunnelNetworkSettings) throws {
        let sem = DispatchSemaphore(value: 0)
        var capturedError: Error?
        setTunnelNetworkSettings(settings) { error in
            capturedError = error
            sem.signal()
        }
        if sem.wait(timeout: .now() + 15.0) == .timedOut {
            throw makeError("Истекло время применения сетевых настроек.")
        }
        if let capturedError {
            throw capturedError
        }
    }

    // MARK: - Stats & Logs

    private func currentStatsSnapshot(version: String) -> TrafficSnapshot {
        let (uptime, errorText) = stateLock.withLock {
            (startedAt.map { Int64(max(0, Date().timeIntervalSince($0))) } ?? 0, lastError)
        }
        return TrafficSnapshot(
            uplinkRate: 0,
            downlinkRate: 0,
            uplinkTotal: 0,
            downlinkTotal: 0,
            memoryBytes: processMemoryBytes(),
            connectionsIn: 0,
            connectionsOut: 0,
            goroutines: 0,
            uptimeSeconds: uptime,
            coreName: "Xray-core",
            coreVersion: version,
            lastError: errorText,
            timestamp: Date()
        )
    }

    private func processMemoryBytes() -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Int64(info.phys_footprint)
    }

    private func appendLog(level: String, message: String) {
        let entry = TunnelLogEntry(timestamp: Date(), level: level, message: message)
        stateLock.withLock {
            logEntries.append(entry)
            if logEntries.count > maxLogs {
                logEntries.removeFirst(logEntries.count - maxLogs)
            }
        }
    }

    private func combinedLogs() -> [TunnelLogEntry] {
        var entries = stateLock.withLock { logEntries }
        if let content = try? String(contentsOf: errorLogURL, encoding: .utf8), !content.isEmpty {
            let lines = content.split(whereSeparator: \.isNewline).suffix(maxLogs)
            for line in lines {
                let text = String(line)
                let level: String
                if text.localizedCaseInsensitiveContains("[Error]") {
                    level = "error"
                } else if text.localizedCaseInsensitiveContains("[Warning]") {
                    level = "warn"
                } else if text.localizedCaseInsensitiveContains("[Debug]") {
                    level = "debug"
                } else {
                    level = "info"
                }
                entries.append(TunnelLogEntry(level: level, message: text))
            }
        }
        if entries.count > maxLogs {
            entries = Array(entries.suffix(maxLogs))
        }
        return entries
    }

    private func sendResponse(_ response: TunnelIPCResponse, to completion: ((Data?) -> Void)?) {
        guard let completion else { return }
        completion(try? JSONEncoder().encode(response))
    }

    private func makeError(_ message: String) -> NSError {
        NSError(domain: "app.kyoclient.xray-tunnel", code: -1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

private extension NSLock {
    func withLock<T>(_ body: () -> T) -> T {
        lock()
        defer { unlock() }
        return body()
    }
}
