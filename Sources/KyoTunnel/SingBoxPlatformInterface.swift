// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import Foundation
import KyoShared
import Libbox
import Network
import NetworkExtension
import Darwin

final class NetworkInterfaceIteratorImpl: NSObject, LibboxNetworkInterfaceIteratorProtocol {
    private var interfaces: [LibboxNetworkInterface]
    private var index = 0

    init(_ interfaces: [LibboxNetworkInterface]) {
        self.interfaces = interfaces
    }

    func hasNext() -> Bool {
        index < interfaces.count
    }

    func next() -> LibboxNetworkInterface? {
        guard index < interfaces.count else { return nil }
        defer { index += 1 }
        return interfaces[index]
    }
}

final class SingBoxPlatformInterface: NSObject, LibboxPlatformInterfaceProtocol, LibboxCommandServerHandlerProtocol {
    weak var tunnel: PacketTunnelProvider?
    private var nwMonitor: NWPathMonitor?
    private var lastNetworkPath: String?
    private var networkSettings: NEPacketTunnelNetworkSettings?

    init(tunnel: PacketTunnelProvider) {
        self.tunnel = tunnel
    }

    func reset() {
        networkSettings = nil
        nwMonitor?.cancel()
        nwMonitor = nil
        lastNetworkPath = nil
    }

    // MARK: - LibboxPlatformInterfaceProtocol

    func openTun(_ options: (any LibboxTunOptionsProtocol)?, ret0_: UnsafeMutablePointer<Int32>?) throws {
        guard let tunnel, let options else {
            throw makeError("Tunnel provider or TUN options unavailable")
        }

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        if options.getAutoRoute() {
            settings.mtu = NSNumber(value: options.getMTU())

            let dnsServerBox = try options.getDNSServerAddress()
            var dnsServers: [String] = []
            while dnsServerBox.hasNext() {
                dnsServers.append(dnsServerBox.next())
            }
            if !dnsServers.isEmpty {
                let dnsSettings = NEDNSSettings(servers: dnsServers)
                dnsSettings.matchDomains = [""]
                settings.dnsSettings = dnsSettings
            }

            var ipv4Addresses: [String] = []
            var ipv4Masks: [String] = []
            if let iter = options.getInet4Address() {
                while iter.hasNext() {
                    if let prefix = iter.next() {
                        ipv4Addresses.append(prefix.address())
                        ipv4Masks.append(prefix.mask())
                    }
                }
            }
            if !ipv4Addresses.isEmpty {
                let ipv4 = NEIPv4Settings(addresses: ipv4Addresses, subnetMasks: ipv4Masks)
                var routes: [NEIPv4Route] = []
                if let iter = options.getInet4RouteAddress() {
                    while iter.hasNext() {
                        if let prefix = iter.next() {
                            routes.append(NEIPv4Route(destinationAddress: prefix.address(), subnetMask: prefix.mask()))
                        }
                    }
                }
                if routes.isEmpty {
                    routes.append(NEIPv4Route.default())
                }
                var excludes: [NEIPv4Route] = []
                if let iter = options.getInet4RouteExcludeAddress() {
                    while iter.hasNext() {
                        if let prefix = iter.next() {
                            excludes.append(NEIPv4Route(destinationAddress: prefix.address(), subnetMask: prefix.mask()))
                        }
                    }
                }
                ipv4.includedRoutes = routes
                ipv4.excludedRoutes = excludes
                settings.ipv4Settings = ipv4
            }

            var ipv6Addresses: [String] = []
            var ipv6Prefixes: [NSNumber] = []
            if let iter = options.getInet6Address() {
                while iter.hasNext() {
                    if let prefix = iter.next() {
                        ipv6Addresses.append(prefix.address())
                        ipv6Prefixes.append(NSNumber(value: prefix.prefix()))
                    }
                }
            }
            if !ipv6Addresses.isEmpty {
                let ipv6 = NEIPv6Settings(addresses: ipv6Addresses, networkPrefixLengths: ipv6Prefixes)
                var routes: [NEIPv6Route] = []
                if let iter = options.getInet6RouteAddress() {
                    while iter.hasNext() {
                        if let prefix = iter.next() {
                            routes.append(NEIPv6Route(destinationAddress: prefix.address(), networkPrefixLength: NSNumber(value: prefix.prefix())))
                        }
                    }
                }
                if routes.isEmpty {
                    routes.append(NEIPv6Route.default())
                }
                var excludes: [NEIPv6Route] = []
                if let iter = options.getInet6RouteExcludeAddress() {
                    while iter.hasNext() {
                        if let prefix = iter.next() {
                            excludes.append(NEIPv6Route(destinationAddress: prefix.address(), networkPrefixLength: NSNumber(value: prefix.prefix())))
                        }
                    }
                }
                ipv6.includedRoutes = routes
                ipv6.excludedRoutes = excludes
                settings.ipv6Settings = ipv6
            }
        } else {
            settings.mtu = NSNumber(value: max(options.getMTU(), 1280))
            var ipv4Addresses: [String] = []
            var ipv4Masks: [String] = []
            if let iter = options.getInet4Address() {
                while iter.hasNext() {
                    if let prefix = iter.next() {
                        ipv4Addresses.append(prefix.address())
                        ipv4Masks.append(prefix.mask())
                    }
                }
            }
            if !ipv4Addresses.isEmpty {
                let ipv4 = NEIPv4Settings(addresses: ipv4Addresses, subnetMasks: ipv4Masks)
                ipv4.includedRoutes = [NEIPv4Route.default()]
                settings.ipv4Settings = ipv4
            }
        }

        if options.isHTTPProxyEnabled() {
            let proxy = NEProxySettings()
            let server = NEProxyServer(address: options.getHTTPProxyServer(), port: Int(options.getHTTPProxyServerPort()))
            proxy.httpServer = server
            proxy.httpsServer = server
            proxy.httpEnabled = true
            proxy.httpsEnabled = true
            var bypass: [String] = []
            if let iter = options.getHTTPProxyBypassDomain() {
                while iter.hasNext() { bypass.append(iter.next()) }
            }
            if !bypass.isEmpty { proxy.exceptionList = bypass }
            var match: [String] = []
            if let iter = options.getHTTPProxyMatchDomain() {
                while iter.hasNext() { match.append(iter.next()) }
            }
            if !match.isEmpty { proxy.matchDomains = match }
            settings.proxySettings = proxy
        }

        networkSettings = settings
        try setNetworkSettingsSync(settings, on: tunnel)

        if let fd = tunnel.packetFlow.value(forKeyPath: "socket.fileDescriptor") as? Int32, fd >= 0 {
            ret0_?.pointee = fd
            return
        }

        let fallbackFD = LibboxGetTunnelFileDescriptor()
        if fallbackFD >= 0 {
            ret0_?.pointee = fallbackFD
            return
        }

        throw makeError("Unable to obtain TUN file descriptor from NEPacketTunnelFlow")
    }

    func usePlatformAutoDetectControl() -> Bool { false }
    func autoDetectControl(_ fd: Int32) throws {}
    func usePlatformBridge() -> Bool { false }
    func usePlatformShell() -> Bool { false }
    func underNetworkExtension() -> Bool { true }
    func underAppStore() -> Bool { false }
    func includeAllNetworks() -> Bool { tunnel?.protocolConfiguration.includeAllNetworks ?? false }
    func localDNSTransport() -> (any LibboxLocalDNSTransportProtocol)? { nil }
    func registerMyInterface(_ name: String?) {}
    func tailscaleHostname() -> String { "" }
    func readWIFIState() -> LibboxWIFIState? { LibboxWIFIState("", wifiBSSID: "") }

    func clearDNSCache() {
        guard let tunnel, let networkSettings else { return }
        tunnel.reasserting = true
        defer { tunnel.reasserting = false }
        try? setNetworkSettingsSync(nil, on: tunnel)
        try? setNetworkSettingsSync(networkSettings, on: tunnel)
    }

    func startDefaultInterfaceMonitor(_ listener: (any LibboxInterfaceUpdateListenerProtocol)?) throws {
        guard let listener else { return }
        let monitor = NWPathMonitor()
        nwMonitor = monitor
        let sem = DispatchSemaphore(value: 0)
        var signaled = false
        monitor.pathUpdateHandler = { [weak self] path in
            self?.handlePathUpdate(path, listener: listener)
            if !signaled {
                signaled = true
                sem.signal()
            }
        }
        monitor.start(queue: DispatchQueue(label: "app.kyoclient.tunnel.nwmonitor"))
        _ = sem.wait(timeout: .now() + 2.0)
    }

    func closeDefaultInterfaceMonitor(_ listener: (any LibboxInterfaceUpdateListenerProtocol)?) throws {
        nwMonitor?.cancel()
        nwMonitor = nil
        lastNetworkPath = nil
    }

    func startNeighborMonitor(_ listener: (any LibboxNeighborUpdateListenerProtocol)?) throws {}
    func closeNeighborMonitor(_ listener: (any LibboxNeighborUpdateListenerProtocol)?) throws {}

    func getInterfaces() throws -> (any LibboxNetworkInterfaceIteratorProtocol) {
        guard let monitor = nwMonitor else {
            return NetworkInterfaceIteratorImpl([])
        }
        let path = monitor.currentPath
        guard path.status != .unsatisfied else {
            return NetworkInterfaceIteratorImpl([])
        }
        let list: [LibboxNetworkInterface] = path.availableInterfaces.map { iface in
            let item = LibboxNetworkInterface()
            item.index = Int32(iface.index)
            item.name = iface.name
            switch iface.type {
            case .wifi: item.type = LibboxInterfaceTypeWIFI
            case .cellular: item.type = LibboxInterfaceTypeCellular
            case .wiredEthernet: item.type = LibboxInterfaceTypeEthernet
            default: item.type = LibboxInterfaceTypeOther
            }
            return item
        }
        return NetworkInterfaceIteratorImpl(list)
    }

    func findConnectionOwner(
        _ ipProtocol: Int32,
        sourceAddress: String?,
        sourcePort: Int32,
        destinationAddress: String?,
        destinationPort: Int32
    ) throws -> LibboxConnectionOwner {
        throw makeError("findConnectionOwner is not available on iOS")
    }

    func checkPlatformShell() throws {
        throw makeError("Platform shell is not available on iOS")
    }

    func createBridge(_ options: LibboxBridgeOptions?) throws -> (any LibboxBridgeSessionProtocol) {
        throw makeError("Platform bridge is not available on iOS")
    }

    func lookupSFTPServer(_ error: NSErrorPointer) -> String {
        error?.pointee = makeError("SFTP server is not available on iOS")
        return ""
    }

    func lookupUser(_ username: String?) throws -> LibboxPlatformUser {
        throw makeError("User lookup is not available on iOS")
    }

    func openShellSession(
        _ user: LibboxPlatformUser?,
        command: String?,
        environ: (any LibboxStringIteratorProtocol)?,
        term: String?,
        rows: Int32,
        cols: Int32
    ) throws -> (any LibboxShellSessionProtocol) {
        throw makeError("Shell session is not available on iOS")
    }

    func readSystemSSHHostKey(_ error: NSErrorPointer) -> String {
        error?.pointee = makeError("System SSH host key is not available on iOS")
        return ""
    }

    func send(_ notification: LibboxNotification?) throws {}
    func cancelNotification(_ identifier: String?, typeID: Int32) throws {}

    // MARK: - LibboxCommandServerHandlerProtocol

    func connectSSHAgent(_ ret0_: UnsafeMutablePointer<Int32>?) throws {
        throw makeError("SSH agent is not available on iOS")
    }

    func getSystemProxyStatus() throws -> LibboxSystemProxyStatus {
        let status = LibboxSystemProxyStatus()
        if let proxy = networkSettings?.proxySettings, proxy.httpServer != nil {
            status.available = true
            status.enabled = proxy.httpEnabled
        } else {
            status.available = false
            status.enabled = false
        }
        return status
    }

    func setSystemProxyEnabled(_ enabled: Bool) throws {
        guard let tunnel, let settings = networkSettings, let proxy = settings.proxySettings, proxy.httpServer != nil else {
            return
        }
        proxy.httpEnabled = enabled
        proxy.httpsEnabled = enabled
        settings.proxySettings = proxy
        try setNetworkSettingsSync(settings, on: tunnel)
    }

    func serviceReload() throws {
        tunnel?.reloadCurrentConfig()
    }

    func serviceStop() throws {
        tunnel?.requestStopFromCore()
    }

    func triggerNativeCrash() throws {
        throw makeError("Disabled in release builds")
    }

    func writeDebugMessage(_ message: String?) {
        guard let message, !message.isEmpty else { return }
        tunnel?.appendLog(level: "info", message: message)
    }

    // MARK: - Helpers

    private func handlePathUpdate(_ path: Network.NWPath, listener: any LibboxInterfaceUpdateListenerProtocol) {
        let description = "\(path.status)|" + path.availableInterfaces.map { "\($0.name)#\($0.index)" }.joined(separator: ",")
        listener.updateNetworkPath(description)
        guard description != lastNetworkPath else { return }
        lastNetworkPath = description
        if path.status != .unsatisfied, let first = path.availableInterfaces.first {
            listener.updateDefaultInterface(first.name, interfaceIndex: Int32(first.index), isExpensive: path.isExpensive, isConstrained: path.isConstrained)
        } else {
            listener.updateDefaultInterface("", interfaceIndex: -1, isExpensive: false, isConstrained: false)
        }
    }

    private func setNetworkSettingsSync(_ settings: NEPacketTunnelNetworkSettings?, on tunnel: NEPacketTunnelProvider) throws {
        let sem = DispatchSemaphore(value: 0)
        var capturedError: Error?
        tunnel.setTunnelNetworkSettings(settings) { error in
            capturedError = error
            sem.signal()
        }
        if sem.wait(timeout: .now() + 15.0) == .timedOut {
            throw makeError("Timed out applying tunnel network settings")
        }
        if let capturedError {
            throw capturedError
        }
    }

    private func makeError(_ message: String) -> NSError {
        NSError(domain: "app.kyoclient.tunnel", code: -1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
