# KyoClient

Минималистичный iOS VPN-клиент на SwiftUI (iOS 26+) в стиле KyoSign с ядром `sing-box` (`Libbox`) и сборкой через [`xtool`](https://github.com/xtool-org/xtool).

## Возможности

- **Ядро `sing-box v1.14.11` (`Libbox`)** в `NEPacketTunnelProvider` (с абстракцией под добавление `Xray-core / LibXray` и переключение ядер).
- **Протоколы:** `vless://` (включая Reality), `vmess://`, `trojan://`, `ss://`, `hysteria2://` / `hy2://`, `tuic://`, base64-подписки и готовый JSON `sing-box`.
- **Интерфейс:** список серверов на весь главный экран, нативная нижняя панель вкладок (`Серверы`, `Маршруты`, `Настройки`) и строка управления прямо над ней (`Подключить` | `Пинг` | `Скорость`), светлая/тёмная тема и акцентные цвета.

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
