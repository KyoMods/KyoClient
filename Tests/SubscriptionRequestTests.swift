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
        let url = URL(string: "https://one.example/sub?token=test")!
        let original = SubscriptionRequest.make(url: url, defaults: defaults)
        let first = profile(original)
        precondition(first.count == 4 && UUID(uuidString: first[0]) != nil)
        precondition(!original.httpShouldHandleCookies)
        let same = URL(string: "https://ONE.example:443/other")!
        precondition(profile(SubscriptionRequest.make(url: same, defaults: UserDefaults(suiteName: suite)!)) == first)
        precondition(profile(SubscriptionRequest.redirected(original, from: same)) == first)
        for other in ["https://two.example", "https://one.example:8443", "http://one.example"] {
            let otherURL = URL(string: other)!
            let request = SubscriptionRequest.make(url: otherURL, defaults: defaults)
            precondition(profile(request)[0] != first[0])
            precondition(profile(SubscriptionRequest.redirected(request, from: url)).isEmpty)
        }
        defaults.set(false, forKey: SubscriptionRequest.enabledKey)
        precondition(profile(SubscriptionRequest.make(url: url, defaults: defaults)).isEmpty)
        defaults.set(true, forKey: SubscriptionRequest.enabledKey)
        precondition(profile(SubscriptionRequest.make(url: url, defaults: defaults)) == first)
        precondition(!defaults.persistentDomain(forName: suite)!.description.contains("token=test"))
        print("Subscription request tests passed")
    }
}
