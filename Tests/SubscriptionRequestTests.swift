// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

// swiftc Sources/KyoClient/Store/SubscriptionRequest.swift Tests/SubscriptionRequestTests.swift -o /tmp/kyo-hwid-tests && /tmp/kyo-hwid-tests
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@main
struct SubscriptionRequestTests {
    @MainActor static func main() {
        let suite = "KyoClient.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let fields = ["X-HWID", "X-Device-OS", "X-Device-Model", "X-Ver-OS"]
        func profile(_ request: URLRequest) -> [String] {
            fields.compactMap { request.value(forHTTPHeaderField: $0) }
        }

        // Dedicated randomProfile() produces distinct valid profiles.
        let r1 = SubscriptionRequest.randomProfile()
        let r2 = SubscriptionRequest.randomProfile()
        precondition(r1["X-HWID"] != r2["X-HWID"] && UUID(uuidString: r1["X-HWID"]!) != nil)

        // Same subscription URL (even with different case/default port/fragment) keeps the exact same profile.
        let url = URL(string: "https://one.example/sub?token=test")!
        let original = SubscriptionRequest.make(url: url, defaults: defaults)
        let first = profile(original)
        precondition(first.count == 4 && UUID(uuidString: first[0]) != nil)
        precondition(!original.httpShouldHandleCookies)

        let sameSub = URL(string: "https://ONE.example:443/sub?token=test#frag")!
        precondition(profile(SubscriptionRequest.make(url: sameSub, defaults: UserDefaults(suiteName: suite)!)) == first)
        precondition(profile(SubscriptionRequest.redirected(original, from: URL(string: "https://ONE.example:443/other")!)) == first)

        // Different subscriptions on the SAME origin get different persistent random profiles.
        let secondSameOrigin = URL(string: "https://one.example/sub?token=other")!
        let secondProfile = profile(SubscriptionRequest.make(url: secondSameOrigin, defaults: defaults))
        precondition(secondProfile[0] != first[0])
        precondition(profile(SubscriptionRequest.make(url: secondSameOrigin, defaults: defaults)) == secondProfile)

        // Different origins get different profiles and strip headers on cross-origin redirect.
        for other in ["https://two.example/sub", "https://one.example:8443/sub", "http://one.example/sub"] {
            let otherURL = URL(string: other)!
            let request = SubscriptionRequest.make(url: otherURL, defaults: defaults)
            precondition(profile(request)[0] != first[0])
            precondition(profile(SubscriptionRequest.redirected(request, from: url)).isEmpty)
        }

        // Legacy origin-keyed profile migrates to the first subscription on that origin only.
        let legacyOrigin = "https://legacy.example:443"
        let legacyProfile = [
            "X-HWID": "11111111-2222-3333-4444-555555555555",
            "X-Device-OS": "iOS",
            "X-Ver-OS": "26.2",
            "X-Device-Model": "iPhone 16",
        ]
        var stored = defaults.dictionary(forKey: "kyoclient.subscriptionProfiles") as? [String: [String: String]] ?? [:]
        stored[legacyOrigin] = legacyProfile
        defaults.set(stored, forKey: "kyoclient.subscriptionProfiles")
        let legacySub1 = URL(string: "https://legacy.example/a")!
        let legacySub2 = URL(string: "https://legacy.example/b")!
        precondition(profile(SubscriptionRequest.make(url: legacySub1, defaults: defaults))[0] == legacyProfile["X-HWID"])
        precondition(profile(SubscriptionRequest.make(url: legacySub1, defaults: defaults))[0] == legacyProfile["X-HWID"])
        precondition(profile(SubscriptionRequest.make(url: legacySub2, defaults: defaults))[0] != legacyProfile["X-HWID"])

        // Disabling randomizeHWID switches to a single stable device profile shared across subscriptions.
        defaults.set(false, forKey: SubscriptionRequest.randomizeKey)
        let fixed1 = profile(SubscriptionRequest.make(url: url, defaults: defaults))
        let fixed2 = profile(SubscriptionRequest.make(url: secondSameOrigin, defaults: defaults))
        precondition(fixed1.count == 4 && fixed1 == fixed2 && fixed1[0] != first[0])

        // Re-enabling randomizeHWID restores each subscription's original random profile.
        defaults.set(true, forKey: SubscriptionRequest.randomizeKey)
        precondition(profile(SubscriptionRequest.make(url: url, defaults: defaults)) == first)
        precondition(profile(SubscriptionRequest.make(url: secondSameOrigin, defaults: defaults)) == secondProfile)

        // Disabling sendHWID omits all headers regardless of randomizeHWID.
        defaults.set(false, forKey: SubscriptionRequest.enabledKey)
        precondition(profile(SubscriptionRequest.make(url: url, defaults: defaults)).isEmpty)
        defaults.set(true, forKey: SubscriptionRequest.enabledKey)
        precondition(profile(SubscriptionRequest.make(url: url, defaults: defaults)) == first)

        // Plaintext query token must never be persisted.
        precondition(!defaults.persistentDomain(forName: suite)!.description.contains("token=test"))
        precondition(!defaults.persistentDomain(forName: suite)!.description.contains("token=other"))
        print("Subscription request tests passed")
    }
}
