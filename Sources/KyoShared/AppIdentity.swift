import Foundation

public enum AppIdentity {
    public static let defaultAppBundleID = "app.kyoclient.ios"
    public static let defaultTunnelBundleID = "app.kyoclient.ios.tunnel"
    public static let defaultAppGroupID = "group.app.kyoclient.ios"

    public static var appBundleID: String {
        Bundle.main.bundleIdentifier ?? defaultAppBundleID
    }

    public static var tunnelBundleID: String {
        // Prefer the actual bundled extension so re-signing with a different bundle ID keeps working.
        if let pluginsURL = Bundle.main.builtInPlugInsURL,
           let items = try? FileManager.default.contentsOfDirectory(
               at: pluginsURL,
               includingPropertiesForKeys: nil,
               options: [.skipsHiddenFiles]
           ) {
            for item in items where item.pathExtension == "appex" {
                let plistURL = item.appendingPathComponent("Info.plist")
                if let dict = NSDictionary(contentsOf: plistURL),
                   let ext = dict["NSExtension"] as? [String: Any],
                   let point = ext["NSExtensionPointIdentifier"] as? String,
                   point == "com.apple.networkextension.packet-tunnel",
                   let bundleID = dict["CFBundleIdentifier"] as? String,
                   !bundleID.isEmpty {
                    return bundleID
                }
            }
        }
        if let configured = Bundle.main.object(forInfoDictionaryKey: "KyoTunnelBundleID") as? String,
           !configured.isEmpty {
            return configured
        }
        return "\(appBundleID).tunnel"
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
        guard let pluginsURL = Bundle.main.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(
                  at: pluginsURL,
                  includingPropertiesForKeys: nil,
                  options: [.skipsHiddenFiles]
              ) else {
            return false
        }
        return items.contains { $0.pathExtension == "appex" }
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
