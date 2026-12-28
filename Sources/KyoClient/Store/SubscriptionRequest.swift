import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum SubscriptionRequest {
    static let enabledKey = "kyoclient.sendHWID"
    private static let profilesKey = "kyoclient.subscriptionProfiles"
    private static let fields = ["X-HWID", "X-Device-OS", "X-Ver-OS", "X-Device-Model"]

    // Credentials, paths and query parameters never enter the profile registry.
    private static func origin(_ url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        return "\(scheme)://\(host):\(url.port ?? (scheme == "https" ? 443 : 80))"
    }

    @MainActor
    static func make(url: URL, defaults: UserDefaults = .standard) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("KyoClient/1.0 (iOS; sing-box)", forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false
        guard defaults.object(forKey: enabledKey) as? Bool ?? true,
              let key = origin(url) else { return request }

        var profiles = defaults.dictionary(forKey: profilesKey) as? [String: [String: String]] ?? [:]
        if profiles[key] == nil {
            profiles[key] = [
                "X-HWID": UUID().uuidString.lowercased(),
                "X-Device-OS": "iOS",
                "X-Ver-OS": ["26.1", "26.2", "26.3", "26.4", "26.5"].randomElement()!,
                "X-Device-Model": ["iPhone 14", "iPhone 15 Pro", "iPhone 16", "iPhone 16 Pro", "iPhone 17"].randomElement()!
            ]
            defaults.set(profiles, forKey: profilesKey)
        }
        for field in fields {
            request.setValue(profiles[key]?[field], forHTTPHeaderField: field)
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
}

final class SubscriptionRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(SubscriptionRequest.redirected(request, from: response.url))
    }
}
