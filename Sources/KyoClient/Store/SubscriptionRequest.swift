// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(UIKit)
import UIKit
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

enum SubscriptionRequest {
    static let enabledKey = "kyoclient.sendHWID"
    static let randomizeKey = "kyoclient.randomizeHWID"
    private static let profilesKey = "kyoclient.subscriptionProfiles"
    private static let deviceHWIDKey = "kyoclient.deviceHWID"
    private static let fields = ["X-HWID", "X-Device-OS", "X-Ver-OS", "X-Device-Model"]

    // Credentials, paths and query parameters are never stored in plaintext in UserDefaults.
    static func origin(_ url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        return "\(scheme)://\(host):\(url.port ?? (scheme == "https" ? 443 : 80))"
    }

    static func subscriptionKey(for url: URL) -> String? {
        guard let base = origin(url) else { return nil }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let path = components?.percentEncodedPath ?? ""
        let query = components?.percentEncodedQuery.map { "?\($0)" } ?? ""
        let canonical = "\(base)\(path)\(query)"
        return "sub:\(sha256Hex(canonical))"
    }

    /// Generates a new randomized device profile for a subscription.
    static func randomProfile() -> [String: String] {
        [
            "X-HWID": UUID().uuidString.lowercased(),
            "X-Device-OS": "iOS",
            "X-Ver-OS": ["26.1", "26.2", "26.3", "26.4", "26.5"].randomElement()!,
            "X-Device-Model": ["iPhone 14", "iPhone 15 Pro", "iPhone 16", "iPhone 16 Pro", "iPhone 17"].randomElement()!,
        ]
    }

    /// Returns a stable single-device profile used when randomization is turned off.
    @MainActor
    static func deviceProfile(defaults: UserDefaults = .standard) -> [String: String] {
        let hwid: String
        #if canImport(UIKit)
        if let vendor = UIDevice.current.identifierForVendor?.uuidString.lowercased(), !vendor.isEmpty {
            hwid = vendor
        } else {
            hwid = stableFallbackHWID(defaults: defaults)
        }
        let version = UIDevice.current.systemVersion
        #else
        hwid = stableFallbackHWID(defaults: defaults)
        let version = "26.0"
        #endif
        return [
            "X-HWID": hwid,
            "X-Device-OS": "iOS",
            "X-Ver-OS": version,
            "X-Device-Model": hardwareModelIdentifier(),
        ]
    }

    /// Resolves the HWID profile for a subscription.
    /// When `randomize` is true, each subscription gets its own persistent random profile.
    @MainActor
    static func profile(for url: URL, randomize: Bool, defaults: UserDefaults = .standard) -> [String: String]? {
        guard randomize else {
            return deviceProfile(defaults: defaults)
        }
        guard let key = subscriptionKey(for: url) else { return nil }

        var profiles = defaults.dictionary(forKey: profilesKey) as? [String: [String: String]] ?? [:]
        if let existing = profiles[key] {
            return existing
        }

        // Preserve previously stored origin-level profile for the first subscription on that origin
        // so updating the app does not consume a new device slot on paid services.
        if let legacyKey = origin(url), let legacy = profiles.removeValue(forKey: legacyKey) {
            profiles[key] = legacy
            defaults.set(profiles, forKey: profilesKey)
            return legacy
        }

        let created = randomProfile()
        profiles[key] = created
        defaults.set(profiles, forKey: profilesKey)
        return created
    }

    @MainActor
    static func make(url: URL, defaults: UserDefaults = .standard) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("KyoClient/1.0 (iOS; sing-box)", forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false
        let sendEnabled = defaults.object(forKey: enabledKey) as? Bool ?? true
        guard sendEnabled else { return request }

        let randomize = defaults.object(forKey: randomizeKey) as? Bool ?? true
        guard let selected = profile(for: url, randomize: randomize, defaults: defaults) else {
            return request
        }
        for field in fields {
            request.setValue(selected[field], forHTTPHeaderField: field)
        }
        return request
    }

    static func redirected(_ request: URLRequest, from source: URL?) -> URLRequest {
        if let source, let destination = request.url, let key = origin(source),
           key == origin(destination) { return request }
        var result = request
        for field in fields { result.setValue(nil, forHTTPHeaderField: field) }
        return result
    }

    private static func stableFallbackHWID(defaults: UserDefaults) -> String {
        if let stored = defaults.string(forKey: deviceHWIDKey), !stored.isEmpty {
            return stored
        }
        let generated = UUID().uuidString.lowercased()
        defaults.set(generated, forKey: deviceHWIDKey)
        return generated
    }

    private static func hardwareModelIdentifier() -> String {
        var info = utsname()
        uname(&info)
        let capacity = MemoryLayout.size(ofValue: info.machine)
        let machine = withUnsafePointer(to: info.machine) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: capacity) {
                String(cString: $0)
            }
        }
        return machine.isEmpty ? "iPhone" : machine
    }

    // Minimal FIPS 180-4 SHA-256 so subscription URLs stay hashed on both iOS and Linux host tests.
    private static func sha256Hex(_ string: String) -> String {
        let k: [UInt32] = [
            0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
            0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
            0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
            0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
            0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
            0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
            0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
            0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
        ]
        var h: [UInt32] = [
            0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
            0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
        ]

        var message = Array(string.utf8)
        let bitLength = UInt64(message.count) * 8
        message.append(0x80)
        while (message.count % 64) != 56 {
            message.append(0)
        }
        for shift in stride(from: 56, through: 0, by: -8) {
            message.append(UInt8((bitLength >> shift) & 0xFF))
        }

        func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }

        var w = [UInt32](repeating: 0, count: 64)
        var offset = 0
        while offset < message.count {
            for i in 0..<16 {
                let j = offset + i * 4
                w[i] = (UInt32(message[j]) << 24)
                    | (UInt32(message[j + 1]) << 16)
                    | (UInt32(message[j + 2]) << 8)
                    | UInt32(message[j + 3])
            }
            for i in 16..<64 {
                let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }

            var a = h[0], b = h[1], c = h[2], d = h[3]
            var e = h[4], f = h[5], g = h[6], hh = h[7]
            for i in 0..<64 {
                let S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                let ch = (e & f) ^ ((~e) & g)
                let temp1 = hh &+ S1 &+ ch &+ k[i] &+ w[i]
                let S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let temp2 = S0 &+ maj

                hh = g
                g = f
                f = e
                e = d &+ temp1
                d = c
                c = b
                b = a
                a = temp1 &+ temp2
            }

            h[0] &+= a; h[1] &+= b; h[2] &+= c; h[3] &+= d
            h[4] &+= e; h[5] &+= f; h[6] &+= g; h[7] &+= hh
            offset += 64
        }

        return h.map { String(format: "%08x", $0) }.joined()
    }
}

final class SubscriptionRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(SubscriptionRequest.redirected(request, from: response.url))
    }
}
