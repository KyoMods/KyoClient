import SwiftUI

/// Instant press feedback on pointer-down (scale 0.94, critically damped spring).
struct PressScaleButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.94

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}
