// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import Foundation

@main
struct ServerLocationTests {
    static func main() {
        for (name, code, title) in [
            ("Латвия 🇱🇻", "LV", "Латвия"), ("Нидерланды 🇳🇱", "NL", "Нидерланды"),
            ("🇫🇮 LTE АВТО", "FI", "LTE АВТО"), ("Германия", "DE", "Германия"),
            ("Sweden", "SE", "Швеция"), ("🇩🇪", "DE", "Германия"),
            ("NL 2", "NL", "NL 2"), ("Мой сервер", nil, "Мой сервер")
        ] {
            let item = ServerLocation(name: name, hint: nil)
            precondition(item.code == code && item.title == title, "\(name) -> \(item)")
        }
        print("Server location tests passed")
    }
}
