// swift-tools-version: 6.2
// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods
import PackageDescription

let package = Package(
    name: "KyoClient",
    platforms: [.iOS("26.0")],
    products: [
        .library(name: "KyoClient", targets: ["KyoClient"]),
        .library(name: "KyoTunnel", targets: ["KyoTunnel"]),
        .library(name: "KyoXrayTunnel", targets: ["KyoXrayTunnel"]),
    ],
    targets: [
        .binaryTarget(
            name: "Libbox",
            path: "SDKs/Libbox.xcframework"
        ),
        .binaryTarget(
            name: "LibXray",
            path: "SDKs/LibXray.xcframework"
        ),
        .target(
            name: "KyoShared",
            path: "Sources/KyoShared",
            linkerSettings: [
                .linkedFramework("NetworkExtension"),
            ]
        ),
        .target(
            name: "KyoTunnel",
            dependencies: ["KyoShared", "Libbox"],
            path: "Sources/KyoTunnel",
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-ObjC",
                    "-Xlinker", "-u", "-Xlinker", "_OBJC_CLASS_$_KyoPacketTunnelProvider",
                ]),
                .linkedLibrary("resolv"),
                .linkedLibrary("c++"),
                .linkedLibrary("z"),
                .linkedFramework("NetworkExtension"),
                .linkedFramework("Network"),
                .linkedFramework("Security"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("UIKit"),
                .linkedFramework("CoreTelephony"),
                .linkedFramework("UniformTypeIdentifiers"),
            ]
        ),
        .target(
            name: "KyoXrayTunnel",
            dependencies: ["KyoShared", "LibXray"],
            path: "Sources/KyoXrayTunnel",
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-ObjC",
                    "-Xlinker", "-u", "-Xlinker", "_OBJC_CLASS_$_KyoXrayPacketTunnelProvider",
                ]),
                .linkedLibrary("resolv"),
                .linkedLibrary("c++"),
                .linkedLibrary("z"),
                .linkedFramework("NetworkExtension"),
                .linkedFramework("Network"),
                .linkedFramework("Security"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("UIKit"),
                .linkedFramework("CoreTelephony"),
                .linkedFramework("UniformTypeIdentifiers"),
            ]
        ),
        .target(
            name: "KyoClient",
            dependencies: ["KyoShared"],
            path: "Sources/KyoClient",
            linkerSettings: [
                .linkedFramework("NetworkExtension"),
                .linkedFramework("Security"),
            ]
        ),
    ],
    swiftLanguageModes: [.v5]
)
