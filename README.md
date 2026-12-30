# KyoClient

Минималистичный iOS VPN-клиент на SwiftUI (iOS 26+) в стиле KyoSign с ядром `sing-box` (`Libbox`) и сборкой через [`xtool`](https://github.com/xtool-org/xtool).

## Возможности

- **Ядро `sing-box v1.14.11` (`Libbox`)** в `NEPacketTunnelProvider` (с абстракцией под добавление `Xray-core / LibXray` и переключение ядер).
- **Протоколы:** `vless://` (включая Reality), `vmess://`, `trojan://`, `ss://`, `hysteria2://` / `hy2://`, `tuic://`, base64-подписки и готовый JSON `sing-box`.
- **Интерфейс** — список серверов с одной нижней строкой управления VPN, пингом и тестом скорости. Настройки открываются шестерёнкой в шапке. Режим маршрутизации доступен в настройках.

## Идентификаторы

- App Bundle ID: `app.kyoclient.ios`
- Tunnel Extension Bundle ID: `app.kyoclient.ios.tunnel`
- App Group: `group.app.kyoclient.ios`

При переподписи другим `.mobileprovision` приложение автоматически читает реальный `CFBundleIdentifier` расширения из `PlugIns/*.appex/Info.plist` и доступный App Group.

## Локальные SDK (вне git, в `SDKs/`)

- `SDKs/Libbox.xcframework` — `sing-box v1.14.11`
- `SDKs/LibXray.xcframework` — `XTLS/libXray v26.12.22` (подготовлен для переключения ядер)
- `SDKs/HevSocks5Tunnel.xcframework` — `Tun2SocksKit 5.20.0`
- `SDKs/geodata/` — `geoip-lite.dat`, `geosite.dat`

## Сборка и установка

```bash
./build.sh
SIGN_PASSWORD="<пароль_p12>" ./sign_and_install.sh
```

## Лицензия

Copyright (C) 2026 KyoMods.

Код KyoClient распространяется под лицензией [GNU Affero General Public License v3.0 or later (`AGPL-3.0-or-later`)](LICENSE).

Сторонние компоненты сохраняют собственные лицензии:
- `SagerNet/sing-box` — GPL-3.0-or-later
- `XTLS/Xray-core` — MPL-2.0
- `XTLS/libXray` — MIT
- `lipis/flag-icons` (`Resources/Flags/`) — MIT
