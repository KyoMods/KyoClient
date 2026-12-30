// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import Foundation
import KyoShared
import Libbox
import NetworkExtension

@objc(KyoPacketTunnelProvider)
public final class PacketTunnelProvider: NEPacketTunnelProvider, LibboxCommandClientHandlerProtocol {
    private let stateLock = NSLock()
    private var commandServer: LibboxCommandServer?
    private var commandClient: LibboxCommandClient?
    private var platformInterface: SingBoxPlatformInterface?
    private var startedAt: Date?
    private var activeConfigJSON: String?
    private var lastError: String?
    private var latestStats: TrafficSnapshot = .empty
    private var logEntries: [TunnelLogEntry] = []
    private let maxLogs = 250
    private let serviceQueue = DispatchQueue(label: "app.kyoclient.tunnel.service")

    override public func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        serviceQueue.async { [weak self] in
            guard let self else {
                completionHandler(nil)
                return
            }
            do {
                try self.startSingBox(options: options)
                completionHandler(nil)
            } catch {
                self.appendLog(level: "error", message: "Start failed: \(error.localizedDescription)")
                self.setState { $0.lastError = error.localizedDescription }
                self.teardownCore()
                completionHandler(error)
            }
        }
    }

    override public func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        serviceQueue.async { [weak self] in
            self?.appendLog(level: "info", message: "Stopping tunnel (reason: \(reason.rawValue))")
            self?.teardownCore()
            completionHandler()
        }
    }

    override public func sleep(completionHandler: @escaping () -> Void) {
        commandServer?.pause()
        completionHandler()
    }

    override public func wake() {
        commandServer?.wake()
    }

    override public func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        guard let request = try? JSONDecoder().decode(TunnelIPCRequest.self, from: messageData) else {
            sendResponse(TunnelIPCResponse(ok: false, message: "Invalid IPC request"), to: completionHandler)
            return
        }

        switch request.command {
        case .stats:
            let snapshot = currentStatsSnapshot()
            sendResponse(TunnelIPCResponse(ok: true, version: LibboxVersion(), stats: snapshot), to: completionHandler)

        case .logs:
            let logs = stateLock.withLock { logEntries }
            sendResponse(TunnelIPCResponse(ok: true, version: LibboxVersion(), logs: logs), to: completionHandler)

        case .clearLogs:
            stateLock.withLock { logEntries.removeAll() }
            sendResponse(TunnelIPCResponse(ok: true, message: "Logs cleared"), to: completionHandler)

        case .version:
            sendResponse(TunnelIPCResponse(ok: true, version: LibboxVersion()), to: completionHandler)

        case .checkConfig:
            guard let config = request.configJSON, !config.isEmpty else {
                sendResponse(TunnelIPCResponse(ok: false, message: "Empty config"), to: completionHandler)
                return
            }
            var err: NSError?
            let ok = LibboxCheckConfig(config, &err)
            sendResponse(TunnelIPCResponse(ok: ok, message: err?.localizedDescription, version: LibboxVersion()), to: completionHandler)

        case .reload:
            guard let config = request.configJSON, !config.isEmpty else {
                sendResponse(TunnelIPCResponse(ok: false, message: "Empty config"), to: completionHandler)
                return
            }
            serviceQueue.async { [weak self] in
                guard let self else { return }
                do {
                    try self.reload(configJSON: config)
                    self.sendResponse(TunnelIPCResponse(ok: true, message: "Reloaded", version: LibboxVersion()), to: completionHandler)
                } catch {
                    self.appendLog(level: "error", message: "Reload failed: \(error.localizedDescription)")
                    self.sendResponse(TunnelIPCResponse(ok: false, message: error.localizedDescription), to: completionHandler)
                }
            }
        }
    }

    // MARK: - Core Lifecycle

    private func startSingBox(options: [String: NSObject]?) throws {
        let configJSON = try resolveConfig(from: options)

        var checkError: NSError?
        if !LibboxCheckConfig(configJSON, &checkError) {
            throw checkError ?? makeError("sing-box configuration check failed")
        }

        let workingDir = SharedStorage.workingDirectoryURL
        let tempDir = SharedStorage.tempDirectoryURL
        let setupOptions = LibboxSetupOptions()
        // Libbox joins basePath and "command.sock" for both ends of its Unix socket.
        // Darwin's sun_path has 104 bytes including the trailing NUL.
        let socketDir = FileManager.default.temporaryDirectory
        var basePath = socketDir.path
        if basePath.hasPrefix("/private/var/") {
            basePath.removeFirst("/private".count)
        }
        guard (basePath + "/command.sock").utf8.count < MemoryLayout.size(ofValue: sockaddr_un().sun_path) else {
            throw makeError("Слишком длинный путь к локальному сокету sing-box")
        }
        setupOptions.basePath = basePath
        setupOptions.workingPath = workingDir.path
        setupOptions.tempPath = tempDir.path
        setupOptions.logMaxLines = 300
        setupOptions.debug = false
        setupOptions.commandServerListenPort = 0
        setupOptions.commandServerSecret = ""
        setupOptions.appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        setupOptions.appMarketingVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"

        var setupError: NSError?
        if !LibboxSetup(setupOptions, &setupError) {
            throw setupError ?? makeError("LibboxSetup failed")
        }

        let interface = SingBoxPlatformInterface(tunnel: self)
        var serverError: NSError?
        guard let server = LibboxNewCommandServer(interface, interface, &serverError) else {
            throw serverError ?? makeError("Failed to create LibboxCommandServer")
        }

        try server.start()
        try server.startOrReloadService(configJSON, options: LibboxOverrideOptions())

        stateLock.withLock {
            self.platformInterface = interface
            self.commandServer = server
            self.activeConfigJSON = configJSON
            self.startedAt = Date()
            self.lastError = nil
            self.latestStats = TrafficSnapshot(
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
                coreVersion: LibboxVersion(),
                lastError: nil,
                timestamp: Date()
            )
        }

        appendLog(level: "info", message: "sing-box \(LibboxVersion()) started")
        startStatsClient()
    }

    private func reload(configJSON: String) throws {
        var checkError: NSError?
        if !LibboxCheckConfig(configJSON, &checkError) {
            throw checkError ?? makeError("sing-box configuration check failed")
        }
        guard let server = stateLock.withLock({ commandServer }) else {
            throw makeError("Core is not running")
        }
        try server.startOrReloadService(configJSON, options: LibboxOverrideOptions())
        try? SharedStorage.writeActiveConfig(configJSON)
        stateLock.withLock {
            activeConfigJSON = configJSON
            lastError = nil
        }
        appendLog(level: "info", message: "Configuration reloaded")
    }

    func reloadCurrentConfig() {
        serviceQueue.async { [weak self] in
            guard let self else { return }
            let config = self.stateLock.withLock { self.activeConfigJSON } ?? SharedStorage.readActiveConfig()
            guard let config else { return }
            do {
                try self.reload(configJSON: config)
            } catch {
                self.appendLog(level: "error", message: "Reload error: \(error.localizedDescription)")
            }
        }
    }

    func requestStopFromCore() {
        serviceQueue.async { [weak self] in
            self?.teardownCore()
            self?.cancelTunnelWithError(nil)
        }
    }

    private func teardownCore() {
        let (client, server, iface) = stateLock.withLock { () -> (LibboxCommandClient?, LibboxCommandServer?, SingBoxPlatformInterface?) in
            let c = commandClient
            let s = commandServer
            let i = platformInterface
            commandClient = nil
            commandServer = nil
            platformInterface = nil
            startedAt = nil
            return (c, s, i)
        }
        try? client?.disconnect()
        try? server?.closeService()
        server?.close()
        iface?.reset()
    }

    private func startStatsClient() {
        let clientOptions = LibboxCommandClientOptions()
        clientOptions.addCommand(LibboxCommandStatus)
        clientOptions.addCommand(LibboxCommandLog)
        clientOptions.statusInterval = 1_000_000_000
        guard let client = LibboxNewCommandClient(self, clientOptions) else {
            return
        }
        stateLock.withLock { commandClient = client }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            do {
                try client.connect()
            } catch {
                self?.appendLog(level: "warn", message: "Stats client connect skipped: \(error.localizedDescription)")
            }
        }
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
        throw makeError("Missing sing-box configuration")
    }

    // MARK: - LibboxCommandClientHandlerProtocol

    public func connected() {}

    public func disconnected(_ message: String?) {
        if let message, !message.isEmpty {
            appendLog(level: "warn", message: "Stats client disconnected: \(message)")
        }
    }

    public func clearLogs() {
        stateLock.withLock { logEntries.removeAll() }
    }

    public func setDefaultLogLevel(_ level: Int32) {}
    public func initializeClashMode(_ modeList: (any LibboxStringIteratorProtocol)?, currentMode: String?) {}
    public func updateClashMode(_ newMode: String?) {}
    public func write(_ events: LibboxConnectionEvents?) {}
    public func writeGroups(_ message: (any LibboxOutboundGroupIteratorProtocol)?) {}
    public func writeOutbounds(_ message: (any LibboxOutboundGroupItemIteratorProtocol)?) {}

    public func writeLogs(_ messageList: (any LibboxLogIteratorProtocol)?) {
        guard let messageList else { return }
        while messageList.hasNext() {
            if let entry = messageList.next() {
                appendLog(level: logLevelName(entry.level), message: entry.message)
            }
        }
    }

    public func writeStatus(_ message: LibboxStatusMessage?) {
        guard let message else { return }
        stateLock.withLock {
            let uptime = startedAt.map { Int64(Date().timeIntervalSince($0)) } ?? 0
            latestStats = TrafficSnapshot(
                uplinkRate: message.uplink,
                downlinkRate: message.downlink,
                uplinkTotal: message.uplinkTotal,
                downlinkTotal: message.downlinkTotal,
                memoryBytes: message.memory,
                connectionsIn: message.connectionsIn,
                connectionsOut: message.connectionsOut,
                goroutines: message.goroutines,
                uptimeSeconds: uptime,
                coreName: "sing-box",
                coreVersion: LibboxVersion(),
                lastError: lastError,
                timestamp: Date()
            )
        }
    }

    // MARK: - Logging & Helpers

    func appendLog(level: String, message: String) {
        let entry = TunnelLogEntry(timestamp: Date(), level: level, message: message)
        stateLock.withLock {
            logEntries.append(entry)
            if logEntries.count > maxLogs {
                logEntries.removeFirst(logEntries.count - maxLogs)
            }
        }
    }

    private func currentStatsSnapshot() -> TrafficSnapshot {
        stateLock.withLock {
            var copy = latestStats
            copy.uptimeSeconds = startedAt.map { Int64(Date().timeIntervalSince($0)) } ?? 0
            copy.lastError = lastError
            copy.timestamp = Date()
            return copy
        }
    }

    private func setState(_ mutate: (PacketTunnelProvider) -> Void) {
        stateLock.withLock { mutate(self) }
    }

    private func sendResponse(_ response: TunnelIPCResponse, to completion: ((Data?) -> Void)?) {
        guard let completion else { return }
        let data = try? JSONEncoder().encode(response)
        completion(data)
    }

    private func logLevelName(_ level: Int32) -> String {
        switch level {
        case 0, 1, 2: return "error"
        case 3: return "warn"
        case 4: return "info"
        default: return "debug"
        }
    }

    private func makeError(_ message: String) -> NSError {
        NSError(domain: "app.kyoclient.tunnel", code: -1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

private extension NSLock {
    func withLock<T>(_ body: () -> T) -> T {
        lock()
        defer { unlock() }
        return body()
    }
}
