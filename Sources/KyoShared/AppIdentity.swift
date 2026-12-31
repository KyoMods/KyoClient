// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import Foundation

public enum AppIdentity {
    public static let modVersion = "v1"
    public static let defaultAppBundleID = "app.kyoclient.ios"
    public static let defaultTunnelBundleID = "app.kyoclient.ios.tunnel"
    public static let defaultXrayTunnelBundleID = "app.kyoclient.ios.xray-tunnel"
    public static let defaultAppGroupID = "group.app.kyoclient.ios"

    public static var appBundleID: String {
        Bundle.main.bundleIdentifier ?? defaultAppBundleID
    }

    public static var tunnelBundleID: String {
        tunnelBundleID(for: .singBox)
    }

    public static func tunnelBundleID(for core: VPNCoreKind) -> String {
        if let matched = bundledPacketTunnelExtensions().first(where: { matches(extension: $0, core: core) }) {
            return matched.bundleID
        }
        switch core {
        case .singBox:
            if let configured = Bundle.main.object(forInfoDictionaryKey: "KyoTunnelBundleID") as? String,
               !configured.isEmpty {
                return configured
            }
            return "\(appBundleID).tunnel"
        case .xray:
            if let configured = Bundle.main.object(forInfoDictionaryKey: "KyoXrayTunnelBundleID") as? String,
               !configured.isEmpty {
                return configured
            }
            return "\(appBundleID).xray-tunnel"
        }
    }

    public static func coreKind(forTunnelBundleID bundleID: String?) -> VPNCoreKind? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if bundleID == tunnelBundleID(for: .xray) || bundleID.hasSuffix(".xray-tunnel") {
            return .xray
        }
        if bundleID == tunnelBundleID(for: .singBox) || bundleID.hasSuffix(".tunnel") {
            return .singBox
        }
        return nil
    }

    public static var appGroupCandidates: [String] {
        var candidates: [String] = []
        if let configured = Bundle.main.object(forInfoDictionaryKey: "KyoAppGroupID") as? String,
           !configured.isEmpty {
            candidates.append(configured)
        }
        if !candidates.contains(defaultAppGroupID) {
            candidates.append(defaultAppGroupID)
        }
        for group in mobileProvisionAppGroups() where !candidates.contains(group) {
            candidates.append(group)
        }
        return candidates
    }

    public static var activeAppGroupID: String? {
        for group in appGroupCandidates {
            if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil {
                return group
            }
        }
        return nil
    }

    public static var sharedContainerURL: URL {
        if let group = activeAppGroupID,
           let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
            return url
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport.appendingPathComponent("KyoClient", isDirectory: true)
    }

    public static var hasTunnelExtension: Bool {
        !bundledPacketTunnelExtensions().isEmpty
    }

    public static func hasTunnelExtension(for core: VPNCoreKind) -> Bool {
        bundledPacketTunnelExtensions().contains { matches(extension: $0, core: core) }
    }

    private struct BundledExtensionInfo {
        let bundleID: String
        let principalClass: String
    }

    private static func bundledPacketTunnelExtensions() -> [BundledExtensionInfo] {
        guard let pluginsURL = Bundle.main.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(
                  at: pluginsURL,
                  includingPropertiesForKeys: nil,
                  options: [.skipsHiddenFiles]
              ) else {
            return []
        }
        var results: [BundledExtensionInfo] = []
        for item in items where item.pathExtension == "appex" {
            let plistURL = item.appendingPathComponent("Info.plist")
            guard let dict = NSDictionary(contentsOf: plistURL),
                  let ext = dict["NSExtension"] as? [String: Any],
                  let point = ext["NSExtensionPointIdentifier"] as? String,
                  point == "com.apple.networkextension.packet-tunnel",
                  let bundleID = dict["CFBundleIdentifier"] as? String,
                  !bundleID.isEmpty else {
                continue
            }
            let principal = ext["NSExtensionPrincipalClass"] as? String ?? ""
            results.append(BundledExtensionInfo(bundleID: bundleID, principalClass: principal))
        }
        return results
    }

    private static func matches(extension info: BundledExtensionInfo, core: VPNCoreKind) -> Bool {
        switch core {
        case .xray:
            return info.principalClass == "KyoXrayPacketTunnelProvider"
                || info.bundleID.hasSuffix(".xray-tunnel")
        case .singBox:
            return info.principalClass == "KyoPacketTunnelProvider"
                || (info.bundleID.hasSuffix(".tunnel") && !info.bundleID.hasSuffix(".xray-tunnel"))
        }
    }

    public static func mobileProvisionSummary() -> ProvisionSummary? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let plist = extractPlist(from: data) else {
            return nil
        }
        let entitlements = plist["Entitlements"] as? [String: Any] ?? [:]
        let appID = entitlements["application-identifier"] as? String ?? "—"
        let teamName = plist["TeamName"] as? String ?? "—"
        let teamID = (plist["TeamIdentifier"] as? [String])?.first ?? "—"
        let expiry = plist["ExpirationDate"] as? Date
        let neCaps = entitlements["com.apple.developer.networking.networkextension"] as? [String] ?? []
        let appGroups = entitlements["com.apple.security.application-groups"] as? [String] ?? []
        let increasedMem = entitlements["com.apple.developer.kernel.increased-memory-limit"] as? Bool ?? false
        return ProvisionSummary(
            applicationIdentifier: appID,
            teamName: teamName,
            teamID: teamID,
            expirationDate: expiry,
            networkExtensions: neCaps,
            appGroups: appGroups,
            hasIncreasedMemoryLimit: increasedMem
        )
    }

    private static func mobileProvisionAppGroups() -> [String] {
        mobileProvisionSummary()?.appGroups ?? []
    }

    private static func extractPlist(from data: Data) -> [String: Any]? {
        guard let startRange = data.range(of: Data("<?xml".utf8)),
              let endRange = data.range(of: Data("</plist>".utf8), in: startRange.lowerBound..<data.endIndex) else {
            return nil
        }
        let xmlData = data.subdata(in: startRange.lowerBound..<endRange.upperBound)
        return (try? PropertyListSerialization.propertyList(from: xmlData, options: [], format: nil)) as? [String: Any]
    }
}

public struct ProvisionSummary: Sendable, Equatable {
    public let applicationIdentifier: String
    public let teamName: String
    public let teamID: String
    public let expirationDate: Date?
    public let networkExtensions: [String]
    public let appGroups: [String]
    public let hasIncreasedMemoryLimit: Bool

    public var hasPacketTunnel: Bool {
        networkExtensions.contains("packet-tunnel-provider")
    }
}
