// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import Foundation

public struct PersistedAppState: Codable, Sendable {
    public var nodes: [ServerNode]
    public var subscriptions: [Subscription]
    public var settings: TunnelSettings

    public init(
        nodes: [ServerNode] = [],
        subscriptions: [Subscription] = [],
        settings: TunnelSettings = TunnelSettings()
    ) {
        self.nodes = nodes
        self.subscriptions = subscriptions
        self.settings = settings
    }
}

public enum SharedStorage {
    private static let stateFilename = "kyoclient-state.json"
    private static let activeConfigFilename = "active-config.json"

    private static var rootURL: URL {
        let dir = AppIdentity.sharedContainerURL
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static var workingDirectoryURL: URL {
        let url = rootURL.appendingPathComponent("Working", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    public static var tempDirectoryURL: URL {
        let url = rootURL.appendingPathComponent("Temp", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    public static func loadState() -> PersistedAppState {
        let url = rootURL.appendingPathComponent(stateFilename)
        guard let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(PersistedAppState.self, from: data) else {
            return PersistedAppState()
        }
        return state
    }

    public static func saveState(_ state: PersistedAppState) {
        let url = rootURL.appendingPathComponent(stateFilename)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(state) else { return }
        try? data.write(to: url, options: .atomic)
    }

    public static func writeActiveConfig(_ configJSON: String) throws {
        let url = rootURL.appendingPathComponent(activeConfigFilename)
        try Data(configJSON.utf8).write(to: url, options: .atomic)
    }

    public static func readActiveConfig() -> String? {
        let url = rootURL.appendingPathComponent(activeConfigFilename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
