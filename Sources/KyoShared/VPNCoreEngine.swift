// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import Foundation

/// Abstraction over tunnel engines so Xray-core (`LibXray`) can be plugged in alongside sing-box (`Libbox`).
public protocol VPNCoreConfigBuilder: Sendable {
    var core: VPNCoreKind { get }
    func buildConfig(for node: ServerNode, settings: TunnelSettings) throws -> String
}

public struct SingBoxCoreConfigBuilder: VPNCoreConfigBuilder {
    public let core: VPNCoreKind = .singBox

    public init() {}

    public func buildConfig(for node: ServerNode, settings: TunnelSettings) throws -> String {
        try SingBoxConfigBuilder.buildConfig(for: node, settings: settings)
    }
}

public struct XrayCoreConfigBuilder: VPNCoreConfigBuilder {
    public let core: VPNCoreKind = .xray

    public init() {}

    public func buildConfig(for node: ServerNode, settings: TunnelSettings) throws -> String {
        try XrayConfigBuilder.buildConfig(for: node, settings: settings)
    }
}

public enum VPNCoreRegistry {
    public static func builder(for core: VPNCoreKind) -> any VPNCoreConfigBuilder {
        switch core {
        case .singBox:
            return SingBoxCoreConfigBuilder()
        case .xray:
            return XrayCoreConfigBuilder()
        }
    }
}
