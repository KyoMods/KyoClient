// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import Foundation
import KyoShared
import Network
import NetworkExtension
import Observation

@MainActor
@Observable
final class VPNStore {
    var showsSettings = false
    var nodes: [ServerNode] = []
    var subscriptions: [Subscription] = []
    var settings: TunnelSettings = TunnelSettings()

    var connectionState: TunnelConnectionState = .disconnected
    var stats: TrafficSnapshot = .empty
    var logs: [TunnelLogEntry] = []

    var isTestingLatency = false
    var pingingNodeIDs: Set<UUID> = []
    var isRunningSpeedTest = false
    var speedTestMbps: Double?
    var isRefreshingSubscriptions = false
    var isPreparingTunnel = false
    var activeError: String?
    var toastMessage: String?

    let provisionSummary: ProvisionSummary?
    let activeAppGroupID: String?

    var hasBundledExtension: Bool {
        AppIdentity.hasTunnelExtension(for: settings.core)
    }

    var tunnelBundleID: String {
        AppIdentity.tunnelBundleID(for: settings.core)
    }

    private var manager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?
    private var pollingTask: Task<Void, Never>?
    private var uptimeTask: Task<Void, Never>?
    private var speedTestTask: Task<Void, Never>?
    private var connectedAt: Date?

    init() {
        let persisted = SharedStorage.loadState()
        var loadedSettings = persisted.settings
        if loadedSettings.selectedNodeID == nil {
            loadedSettings.selectedNodeID = persisted.nodes.first?.id
        }
        self.nodes = persisted.nodes
        self.subscriptions = persisted.subscriptions
        self.settings = loadedSettings
        self.provisionSummary = AppIdentity.mobileProvisionSummary()
        self.activeAppGroupID = AppIdentity.activeAppGroupID
        observeVPNStatusChanges()
    }

    var selectedNode: ServerNode? {
        if let id = settings.selectedNodeID,
           let match = nodes.first(where: { $0.id == id }) {
            return match
        }
        return nodes.first
    }

    var selectedLatencyMs: Int? {
        selectedNode?.latencyMs
    }

    var isPingingSelected: Bool {
        if isTestingLatency { return true }
        if let id = selectedNode?.id {
            return pingingNodeIDs.contains(id)
        }
        return false
    }

    var currentUptimeText: String {
        ByteFormat.duration(stats.uptimeSeconds)
    }

    func bootstrap() async {
        await loadTunnelManager()
    }

    func persist() {
        SharedStorage.saveState(
            PersistedAppState(nodes: nodes, subscriptions: subscriptions, settings: settings)
        )
    }

    // MARK: - Tunnel Control

    func toggleConnection() async {
        if connectionState == .connected || connectionState == .connecting || connectionState == .reasserting {
            disconnect()
        } else {
            await connect()
        }
    }

    func connect() async {
        activeError = nil
        guard let node = selectedNode else {
            activeError = "Добавьте и выберите сервер, чтобы подключиться."
            showsSettings = false
            return
        }
        guard settings.core.isImplemented else {
            activeError = "Ядро \(settings.core.displayName) ещё подключается. Используйте sing-box."
            return
        }
        guard hasBundledExtension else {
            activeError = "В сборке отсутствует расширение туннеля (\(tunnelBundleID))."
            return
        }

        isPreparingTunnel = true
        defer { isPreparingTunnel = false }

        do {
            let configJSON = try VPNCoreRegistry.builder(for: settings.core).buildConfig(for: node, settings: settings)
            try SharedStorage.writeActiveConfig(configJSON)

            let settingsJSON = encodeSettingsJSON()
            let mgr = try await ensureTunnelManager(node: node, configJSON: configJSON, settingsJSON: settingsJSON)
            var options: [String: NSObject] = [
                "configContent": NSString(string: configJSON),
                "core": NSString(string: settings.core.rawValue),
                "settingsJSON": NSString(string: settingsJSON),
            ]
            if let shareURI = node.originalURI, !shareURI.isEmpty {
                options["shareURI"] = NSString(string: shareURI)
            }
            try mgr.connection.startVPNTunnel(options: options)
        } catch {
            activeError = "Не удалось запустить VPN: \(error.localizedDescription)"
        }
    }

    func disconnect() {
        manager?.connection.stopVPNTunnel()
        stopPolling()
    }

    func reloadActiveConfigIfConnected() async {
        persist()
        guard connectionState == .connected,
              let node = selectedNode,
              let session = manager?.connection as? NETunnelProviderSession else {
            return
        }
        do {
            let configJSON = try VPNCoreRegistry.builder(for: settings.core).buildConfig(for: node, settings: settings)
            try SharedStorage.writeActiveConfig(configJSON)
            if let resp = await sendIPC(
                TunnelIPCRequest(command: .reload, configJSON: configJSON, shareURI: node.originalURI),
                session: session
            ) {
                if resp.ok {
                    showToast("Конфигурация обновлена")
                } else {
                    activeError = resp.message ?? "Ошибка перезагрузки конфига"
                }
            }
        } catch {
            activeError = "Ошибка генерации конфига: \(error.localizedDescription)"
        }
    }

    func generatedConfigPreview(for node: ServerNode) -> String {
        (try? VPNCoreRegistry.builder(for: settings.core).buildConfig(for: node, settings: settings))
            ?? "{}"
    }

    func resetVPNConfiguration() async {
        disconnect()
        do {
            let managers = try await NETunnelProviderManager.loadAllFromPreferences()
            for mgr in managers {
                try await mgr.removeFromPreferences()
            }
            manager = nil
            connectionState = .disconnected
            showToast("Профиль VPN сброшен")
        } catch {
            activeError = "Не удалось сбросить профиль: \(error.localizedDescription)"
        }
    }

    // MARK: - Nodes & Subscriptions

    func selectNode(_ node: ServerNode) async {
        settings.selectedNodeID = node.id
        persist()
        if connectionState == .connected {
            await reloadActiveConfigIfConnected()
        }
    }

    func importNodes(from rawInput: String) throws -> Int {
        let imported = try ShareLinkParser.parseMany(rawInput)
        nodes.insert(contentsOf: imported, at: 0)
        if settings.selectedNodeID == nil || !nodes.contains(where: { $0.id == settings.selectedNodeID }) {
            settings.selectedNodeID = imported.first?.id
        }
        persist()
        showToast(imported.count == 1 ? "Добавлен: \(imported[0].name)" : "Добавлено серверов: \(imported.count)")
        return imported.count
    }

    func addSubscription(name: String, urlString: String) async throws -> Int {
        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedURL),
              url.scheme == "https" || url.scheme == "http" else {
            throw ShareLinkParserError.invalidURL("нужен адрес http:// или https://")
        }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let sub = Subscription(
            name: cleanName.isEmpty ? (url.host ?? "Подписка") : cleanName,
            urlString: trimmedURL
        )
        let fetched = try await fetchSubscriptionNodes(sub)
        var updatedSub = sub
        updatedSub.lastUpdated = Date()
        updatedSub.nodeCount = fetched.count
        subscriptions.insert(updatedSub, at: 0)
        nodes.insert(contentsOf: fetched, at: 0)
        if settings.selectedNodeID == nil {
            settings.selectedNodeID = fetched.first?.id
        }
        persist()
        showToast("Подписка добавлена (\(fetched.count))")
        return fetched.count
    }

    func refreshSubscription(_ sub: Subscription) async {
        isRefreshingSubscriptions = true
        defer { isRefreshingSubscriptions = false }
        do {
            let fetched = try await fetchSubscriptionNodes(sub)
            nodes.removeAll { $0.subscriptionID == sub.id }
            nodes.insert(contentsOf: fetched, at: 0)
            if let idx = subscriptions.firstIndex(where: { $0.id == sub.id }) {
                subscriptions[idx].lastUpdated = Date()
                subscriptions[idx].nodeCount = fetched.count
            }
            if let selected = settings.selectedNodeID,
               !nodes.contains(where: { $0.id == selected }) {
                settings.selectedNodeID = nodes.first?.id
            }
            persist()
            showToast("Обновлено серверов: \(fetched.count)")
        } catch {
            activeError = "Не удалось обновить «\(sub.name)»: \(error.localizedDescription)"
        }
    }

    func refreshAllSubscriptions() async {
        guard !subscriptions.isEmpty else { return }
        isRefreshingSubscriptions = true
        defer { isRefreshingSubscriptions = false }
        for sub in subscriptions {
            await refreshSubscription(sub)
        }
    }

    func deleteNode(_ node: ServerNode) {
        nodes.removeAll { $0.id == node.id }
        if settings.selectedNodeID == node.id {
            settings.selectedNodeID = nodes.first?.id
        }
        persist()
    }

    func deleteSubscription(_ sub: Subscription) {
        subscriptions.removeAll { $0.id == sub.id }
        nodes.removeAll { $0.subscriptionID == sub.id }
        if let selected = settings.selectedNodeID,
           !nodes.contains(where: { $0.id == selected }) {
            settings.selectedNodeID = nodes.first?.id
        }
        persist()
    }

    // MARK: - Latency & Speed Test

    func pingSelectedNode() async {
        guard let node = selectedNode else {
            showToast("Нет выбранного сервера")
            return
        }
        await testLatency(for: node)
    }

    func testLatency(for node: ServerNode) async {
        guard node.proto != .customJSON, node.port > 0 else { return }
        guard !isTestingLatency, pingingNodeIDs.insert(node.id).inserted else { return }
        defer { pingingNodeIDs.remove(node.id) }
        let ms = await Self.measureTCPConnect(host: node.server, port: node.port)
        if let idx = nodes.firstIndex(where: { $0.id == node.id }) {
            nodes[idx].latencyMs = ms
            nodes[idx].lastTestedAt = Date()
            persist()
        }
    }

    /// Uses plain concurrent Tasks rather than `withTaskGroup` to avoid an iOS 27 runtime crash.
    func testAllLatencies() async {
        let targets = nodes.filter { !pingingNodeIDs.contains($0.id) && $0.proto != .customJSON && $0.port > 0 }
        guard !targets.isEmpty, !isTestingLatency else { return }
        pingingNodeIDs.formUnion(targets.map(\.id))
        isTestingLatency = true
        defer { isTestingLatency = false }

        let tasks = targets.map { node in
            Task { () -> (UUID, Int?) in
                let ms = await Self.measureTCPConnect(host: node.server, port: node.port)
                return (node.id, ms)
            }
        }
        for task in tasks {
            let (id, ms) = await task.value
            pingingNodeIDs.remove(id)
            if let idx = nodes.firstIndex(where: { $0.id == id }) {
                nodes[idx].latencyMs = ms
                nodes[idx].lastTestedAt = Date()
            }
        }
        persist()
        showToast("Пинг обновлён")
    }

    func toggleSpeedTest() {
        if isRunningSpeedTest {
            speedTestMbps = nil
            speedTestTask?.cancel()
            speedTestTask = nil
            isRunningSpeedTest = false
            return
        }
        isRunningSpeedTest = true
        speedTestMbps = nil
        speedTestTask = Task { [weak self] in
            guard let self else { return }
            let result = await self.measureDownloadSpeedMbps()
            guard !Task.isCancelled else { return }
            if let result {
                self.speedTestMbps = result
            } else {
                self.speedTestMbps = nil
                self.showToast("Не удалось замерить скорость")
            }
            self.isRunningSpeedTest = false
            self.speedTestTask = nil
        }
    }

    // MARK: - Core, Logs, Deep Links

    func selectCore(_ core: VPNCoreKind) {
        guard core.isImplemented else {
            showToast("\(core.displayName) будет доступен в следующем обновлении")
            return
        }
        guard settings.core != core else { return }
        if connectionState.isActive || connectionState.isBusy || isPreparingTunnel {
            showToast("Отключите VPN, чтобы сменить ядро")
            return
        }
        settings.core = core
        persist()
        showToast("Ядро: \(core.displayName)")
    }

    func refreshLogs() async {
        guard let session = manager?.connection as? NETunnelProviderSession else { return }
        if let resp = await sendIPC(TunnelIPCRequest(command: .logs), session: session),
           let newLogs = resp.logs {
            logs = newLogs
        }
    }

    func clearLogs() async {
        logs.removeAll()
        guard let session = manager?.connection as? NETunnelProviderSession else { return }
        _ = await sendIPC(TunnelIPCRequest(command: .clearLogs), session: session)
    }

    func handleIncomingURL(_ url: URL) {
        let raw = url.absoluteString
        let supportedSchemes = ["vless", "vmess", "trojan", "ss", "hysteria2", "hy2", "tuic"]
        if let scheme = url.scheme?.lowercased(), supportedSchemes.contains(scheme) {
            do {
                _ = try importNodes(from: raw)
                showsSettings = false
            } catch {
                activeError = error.localizedDescription
            }
        } else if url.scheme?.lowercased() == "kyoclient",
                  let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let configURL = components.queryItems?.first(where: { $0.name == "url" })?.value {
            Task {
                do {
                    _ = try await addSubscription(name: "", urlString: configURL)
                    showsSettings = false
                } catch {
                    activeError = error.localizedDescription
                }
            }
        }
    }

    func showToast(_ text: String) {
        toastMessage = text
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.0))
            if !Task.isCancelled, self?.toastMessage == text {
                self?.toastMessage = nil
            }
        }
    }

    // MARK: - Private

    private func measureDownloadSpeedMbps() async -> Double? {
        let endpoints = [
            "https://speed.cloudflare.com/__down?bytes=8000000",
            "https://proof.ovh.net/files/10Mb.dat",
        ]
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 6
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        for rawURL in endpoints {
            guard !Task.isCancelled, let url = URL(string: rawURL) else { continue }
            var req = URLRequest(url: url)
            req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            do {
                let (bytes, response) = try await session.bytes(for: req)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    continue
                }
                let start = ContinuousClock.now
                var lastReport = start
                var received: Int64 = 0
                var lastMbps: Double = 0
                for try await _ in bytes {
                    if Task.isCancelled { return nil }
                    received += 1
                    if received & 0x3FFF == 0 {
                        let now = ContinuousClock.now
                        let elapsed = durationSeconds(now - start)
                        if elapsed >= 0.15 && durationSeconds(now - lastReport) >= 0.15 {
                            lastReport = now
                            lastMbps = (Double(received) * 8.0) / (elapsed * 1_000_000.0)
                            self.speedTestMbps = lastMbps
                        }
                        if elapsed >= 4.5 {
                            break
                        }
                    }
                }
                let totalElapsed = max(0.05, durationSeconds(ContinuousClock.now - start))
                if received > 0 {
                    let finalMbps = (Double(received) * 8.0) / (totalElapsed * 1_000_000.0)
                    return finalMbps
                }
            } catch {
                continue
            }
        }
        return nil
    }

    private func durationSeconds(_ d: Duration) -> Double {
        Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
    }

    private func encodeSettingsJSON() -> String {
        guard let data = try? JSONEncoder().encode(settings),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    private func loadTunnelManager() async {
        do {
            let managers = try await NETunnelProviderManager.loadAllFromPreferences()
            let active = managers.first {
                let st = $0.connection.status
                return st == .connected || st == .connecting || st == .reasserting
            }
            let matching = managers.first {
                ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == tunnelBundleID
            }
            if let existing = active ?? matching ?? managers.first {
                manager = existing
                if active != nil,
                   let bundleID = (existing.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier,
                   let core = AppIdentity.coreKind(forTunnelBundleID: bundleID),
                   settings.core != core {
                    settings.core = core
                    persist()
                }
                syncState(from: existing.connection.status)
            } else {
                connectionState = .disconnected
            }
        } catch {
            connectionState = .disconnected
        }
    }

    private func ensureTunnelManager(node: ServerNode, configJSON: String, settingsJSON: String) async throws -> NETunnelProviderManager {
        let managers = try await NETunnelProviderManager.loadAllFromPreferences()
        let mgr = managers.first ?? NETunnelProviderManager()
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = tunnelBundleID
        proto.serverAddress = node.proto == .customJSON ? "KyoClient" : node.server
        var providerConfig: [String: Any] = [
            "configContent": configJSON,
            "core": settings.core.rawValue,
            "settingsJSON": settingsJSON,
        ]
        if let shareURI = node.originalURI, !shareURI.isEmpty {
            providerConfig["shareURI"] = shareURI
        }
        proto.providerConfiguration = providerConfig
        proto.includeAllNetworks = false
        proto.disconnectOnSleep = false
        mgr.protocolConfiguration = proto
        mgr.localizedDescription = "KyoClient"
        mgr.isEnabled = true

        try await mgr.saveToPreferences()
        try await mgr.loadFromPreferences()
        manager = mgr
        return mgr
    }

    private func observeVPNStatusChanges() {
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let connection = notification.object as? NEVPNConnection else { return }
            Task { @MainActor in
                self.syncState(from: connection.status)
            }
        }
    }

    private func syncState(from status: NEVPNStatus) {
        switch status {
        case .invalid:
            connectionState = .invalid
            stopPolling()
        case .disconnected:
            connectionState = .disconnected
            connectedAt = nil
            stats.uplinkRate = 0
            stats.downlinkRate = 0
            stats.uptimeSeconds = 0
            stopPolling()
        case .connecting:
            connectionState = .connecting
        case .connected:
            connectionState = .connected
            if connectedAt == nil {
                connectedAt = manager?.connection.connectedDate ?? Date()
            }
            startPolling()
        case .reasserting:
            connectionState = .reasserting
        case .disconnecting:
            connectionState = .disconnecting
            stopPolling()
        @unknown default:
            connectionState = .disconnected
        }
    }

    private func startPolling() {
        guard pollingTask == nil else { return }
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.pollStats()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        uptimeTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if let start = self.connectedAt {
                    self.stats.uptimeSeconds = Int64(max(0, Date().timeIntervalSince(start)))
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
        uptimeTask?.cancel()
        uptimeTask = nil
    }

    private func pollStats() async {
        guard let session = manager?.connection as? NETunnelProviderSession else { return }
        guard let resp = await sendIPC(TunnelIPCRequest(command: .stats), session: session),
              let incoming = resp.stats else { return }
        stats = incoming
        if let start = connectedAt {
            stats.uptimeSeconds = max(stats.uptimeSeconds, Int64(max(0, Date().timeIntervalSince(start))))
        }
    }

    private func sendIPC(_ request: TunnelIPCRequest, session: NETunnelProviderSession) async -> TunnelIPCResponse? {
        guard let payload = try? JSONEncoder().encode(request) else { return nil }
        return await withCheckedContinuation { continuation in
            do {
                try session.sendProviderMessage(payload) { data in
                    guard let data,
                          let response = try? JSONDecoder().decode(TunnelIPCResponse.self, from: data) else {
                        continuation.resume(returning: nil)
                        return
                    }
                    continuation.resume(returning: response)
                }
            } catch {
                continuation.resume(returning: nil)
            }
        }
    }

    private func fetchSubscriptionNodes(_ sub: Subscription) async throws -> [ServerNode] {
        guard let url = URL(string: sub.urlString) else {
            throw ShareLinkParserError.invalidURL("неверный адрес подписки")
        }
        let request = SubscriptionRequest.make(url: url)
        let (data, response) = try await URLSession.shared.data(for: request, delegate: SubscriptionRedirectDelegate())
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ShareLinkParserError.invalidURL("HTTP \(http.statusCode)")
        }
        guard let body = String(data: data, encoding: .utf8) else {
            throw ShareLinkParserError.unsupportedFormat
        }
        return try ShareLinkParser.parseMany(body, subscriptionID: sub.id)
    }

    private static func measureTCPConnect(host: String, port: Int) async -> Int? {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { return nil }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let start = ContinuousClock.now
        let gate = OnceContinuation()

        return await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "app.kyoclient.ping")
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let elapsed = ContinuousClock.now - start
                    let ms = Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
                    connection.cancel()
                    gate.resume(continuation, with: max(1, ms))
                case .failed, .cancelled:
                    connection.cancel()
                    gate.resume(continuation, with: nil)
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 3.0) {
                connection.cancel()
                gate.resume(continuation, with: nil)
            }
        }
    }
}

private final class OnceContinuation: @unchecked Sendable {
    private let lock = NSLock()
    private var resumed = false

    func resume(_ continuation: CheckedContinuation<Int?, Never>, with value: Int?) {
        lock.lock()
        guard !resumed else {
            lock.unlock()
            return
        }
        resumed = true
        lock.unlock()
        continuation.resume(returning: value)
    }
}
