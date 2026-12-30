// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import Foundation
import LibXray

enum LibXrayBridgeError: LocalizedError {
    case encodingFailed
    case emptyResponse
    case invocationFailed(String)

    var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return "Не удалось закодировать запрос к LibXray."
        case .emptyResponse:
            return "Пустой ответ от LibXray."
        case .invocationFailed(let message):
            return message
        }
    }
}

enum LibXrayBridge {
    private static let apiVersion = 3
    private static let lock = NSLock()

    static func convertShareLink(_ text: String) throws -> String {
        let raw = try invoke(method: "convertShareLinksToXrayJson", payload: ["text": text])
        guard let data = raw.data(using: .utf8),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let success = json["success"] as? Bool else {
            throw LibXrayBridgeError.emptyResponse
        }
        guard success, let dataObject = json["data"] else {
            let errText = (json["error"] as? String) ?? "Не удалось разобрать ссылку для Xray"
            throw LibXrayBridgeError.invocationFailed(errText)
        }
        let convertedData = try JSONSerialization.data(withJSONObject: dataObject, options: [])
        guard let converted = String(data: convertedData, encoding: .utf8) else {
            throw LibXrayBridgeError.emptyResponse
        }
        return converted
    }

    static func testXray(configJSON: String) throws {
        _ = try invokeChecked(method: "testXray", payload: ["xrayJson": configJSON])
    }

    static func runXray(configJSON: String) throws {
        _ = try invokeChecked(method: "runXray", payload: ["xrayJson": configJSON])
    }

    static func stopXray() throws {
        _ = try invokeChecked(method: "stopXray", payload: [:])
    }

    static func xrayVersion() -> String {
        guard let data = try? invokeChecked(method: "xrayVersion", payload: [:]),
              let dict = data as? [String: Any],
              let version = dict["version"] as? String,
              !version.isEmpty else {
            return "v26.12.22"
        }
        return version.hasPrefix("v") ? version : "v\(version)"
    }

    static func isRunning() -> Bool {
        guard let data = try? invokeChecked(method: "getXrayState", payload: [:]),
              let dict = data as? [String: Any],
              let running = dict["running"] as? Bool else {
            return false
        }
        return running
    }

    private static func invokeChecked(method: String, payload: [String: Any]) throws -> Any? {
        let raw = try invoke(method: method, payload: payload)
        guard let data = raw.data(using: .utf8),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let success = json["success"] as? Bool else {
            throw LibXrayBridgeError.emptyResponse
        }
        guard success else {
            let errText = (json["error"] as? String) ?? "LibXray error"
            throw LibXrayBridgeError.invocationFailed(errText)
        }
        return json["data"]
    }

    private static func invoke(method: String, payload: [String: Any]) throws -> String {
        let body: [String: Any] = [
            "apiVersion": apiVersion,
            "method": method,
            "payload": payload,
        ]
        let data = try JSONSerialization.data(withJSONObject: body, options: [])
        guard let requestJSON = String(data: data, encoding: .utf8) else {
            throw LibXrayBridgeError.encodingFailed
        }

        lock.lock()
        defer { lock.unlock() }

        return try requestJSON.withCString { cReq in
            let mutableReq = UnsafeMutablePointer(mutating: cReq)
            guard let cResp = CGoInvoke(mutableReq) else {
                throw LibXrayBridgeError.emptyResponse
            }
            defer { CGoFree(cResp) }
            return String(cString: cResp)
        }
    }
}
