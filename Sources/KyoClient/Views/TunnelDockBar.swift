import KyoShared
import SwiftUI

/// Single-row floating Liquid Glass control bar mounted directly above the tab bar:
/// Connect / Disconnect | Ping | Speed Test — equal typography and balanced proportions.
struct TunnelDockBar: View {
    @Environment(VPNStore.self) private var store
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    private var isConnected: Bool {
        store.connectionState == .connected
    }

    private var isBusy: Bool {
        store.connectionState.isBusy || store.isPreparingTunnel
    }

    private var connectTitle: String {
        switch store.connectionState {
        case .connected: return "Отключить"
        case .connecting, .reasserting: return "Подкл…"
        case .disconnecting: return "Стоп…"
        case .disconnected, .invalid: return store.isPreparingTunnel ? "Подкл…" : "Подключить"
        }
    }

    private var pingLabel: String {
        if let ms = store.selectedLatencyMs {
            return "\(ms) мс"
        }
        return "Пинг"
    }

    private var speedLabel: String {
        if let mbps = store.speedTestMbps {
            if mbps >= 100 {
                return "\(Int(mbps.rounded())) Мб/с"
            }
            return String(format: "%.1f Мб/с", mbps)
        }
        return store.isRunningSpeedTest ? "…" : "Скорость"
    }

    var body: some View {
        HStack(spacing: 0) {
            connectButton

            Spacer(minLength: 8)

            HStack(spacing: 0) {
                pingButton

                divider
                    .padding(.horizontal, 10)

                speedButton
            }
            .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 44)
        .sensoryFeedback(.impact(weight: .medium), trigger: store.connectionState)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color(.separator).opacity(0.45))
            .frame(width: 0.5, height: 16)
    }

    private var connectButton: some View {
        Button {
            Task { await store.toggleConnection() }
        } label: {
            HStack(spacing: 5) {
                if isBusy {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(isConnected ? .white : .primary)
                } else {
                    Image(systemName: isConnected ? "stop.fill" : "power")
                        .font(.caption.weight(.semibold))
                }
                if placement != .inline {
                    Text(connectTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(isBusy ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
            .padding(.horizontal, placement == .inline ? 10 : 14)
            .frame(height: 32)
            .background(connectBackground, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressScaleButtonStyle(scale: 0.95))
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(2)
        .animation(.easeOut(duration: 0.18), value: store.connectionState)
        .accessibilityLabel(isConnected ? "Отключить VPN" : "Подключить VPN")
    }

    private var connectBackground: AnyShapeStyle {
        if isBusy {
            return AnyShapeStyle(Color(.tertiarySystemFill))
        }
        if isConnected {
            return AnyShapeStyle(Appearance.semanticGreen)
        }
        return AnyShapeStyle(.tint)
    }

    private var pingButton: some View {
        Button {
            Task { await store.pingSelectedNode() }
        } label: {
            HStack(spacing: 5) {
                if store.isPingingSelected {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: "bolt.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(store.selectedLatencyMs != nil ? Appearance.latencyColor(store.selectedLatencyMs) : .secondary)
                }
                Text(pingLabel)
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(store.selectedLatencyMs != nil ? Appearance.latencyColor(store.selectedLatencyMs) : .primary)
                    .lineLimit(1)
                    .contentTransition(.numericText())
            }
            .frame(minHeight: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleButtonStyle(scale: 0.95))
        .contextMenu {
            Button("Проверить текущий", systemImage: "bolt") {
                Task { await store.pingSelectedNode() }
            }
            Button("Проверить все серверы", systemImage: "bolt.horizontal") {
                Task { await store.testAllLatencies() }
            }
        }
        .accessibilityLabel("Пинг: \(pingLabel)")
    }

    private var speedButton: some View {
        Button {
            store.toggleSpeedTest()
        } label: {
            HStack(spacing: 5) {
                if store.isRunningSpeedTest {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: "speedometer")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(store.speedTestMbps != nil ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
                Text(speedLabel)
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .contentTransition(.numericText())
            }
            .frame(minHeight: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleButtonStyle(scale: 0.95))
        .accessibilityLabel(store.isRunningSpeedTest ? "Остановить тест скорости" : "Тест скорости: \(speedLabel)")
    }
}
