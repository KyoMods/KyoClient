// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import Foundation

struct ServerLocation {
    let code: String?
    let title: String

    private static let ru = Locale(identifier: "ru")
    private static let regions = Set(Locale.Region.isoRegions.map(\.identifier).filter { $0.count == 2 })
    private static let names: [String: String] = {
        var result = ["uk": "GB", "usa": "US", "россия": "RU", "англия": "GB", "голландия": "NL"]
        for code in regions {
            for locale in [ru, Locale(identifier: "en")] {
                if let name = locale.localizedString(forRegionCode: code) {
                    result[name.lowercased()] = code
                }
            }
        }
        return result
    }()

    init(name: String, hint: String?) {
        var flag: String?
        var clean = ""
        for character in name {
            let scalars = character.unicodeScalars
            if scalars.count == 2, scalars.allSatisfy({ (0x1F1E6...0x1F1FF).contains($0.value) }) {
                let key = String(decoding: scalars.map { UInt8($0.value - 0x1F1E6 + 65) }, as: UTF8.self)
                if flag == nil { flag = key }
                clean.append(" ")
            } else {
                clean.append(character)
            }
        }
        clean = clean.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " |-–—"))
        let words = clean.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let match = flag ?? hint.flatMap(Self.lookup) ?? Self.names[clean.lowercased()]
            ?? words.lazy.compactMap { Self.names[$0.lowercased()] }.first
            ?? words.first.flatMap { $0 == $0.uppercased() ? Self.lookup($0) : nil }
        code = match
        if let match, clean.isEmpty || clean.uppercased() == match || Self.names[clean.lowercased()] == match {
            title = Self.ru.localizedString(forRegionCode: match) ?? match
        } else {
            title = clean.isEmpty ? name : clean
        }
    }

    private static func lookup(_ value: String) -> String? {
        let key = value.uppercased()
        return regions.contains(key) ? key : names[value.lowercased()]
    }
}
