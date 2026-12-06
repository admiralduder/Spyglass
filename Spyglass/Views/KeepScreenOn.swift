import SwiftUI
import UIKit

/// Stops the phone from dimming and locking while any screen says video is playing.
@MainActor
enum ScreenAwake {
    private static var holders = 0

    static func hold(_ on: Bool) {
        holders = max(0, holders + (on ? 1 : -1))
        UIApplication.shared.isIdleTimerDisabled = holders > 0
    }
}

/// One screen's claim on keeping the screen on. Lives as long as the screen does,
/// so it lets go when the screen is closed, even while full screen covers it.
@MainActor
private final class ScreenAwakeClaim {
    var isHeld = false {
        didSet { if isHeld != oldValue { ScreenAwake.hold(isHeld) } }
    }

    deinit {
        if isHeld { MainActor.assumeIsolated { ScreenAwake.hold(false) } }
    }
}

private struct KeepsScreenOn: ViewModifier {
    let isOn: Bool
    @State private var claim = ScreenAwakeClaim()

    func body(content: Content) -> some View {
        content
            .onAppear { claim.isHeld = isOn }
            .onChange(of: isOn) { _, on in claim.isHeld = on }
    }
}

extension View {
    /// Keeps the screen from dimming or locking while `isOn` is true.
    func keepsScreenOn(_ isOn: Bool) -> some View {
        modifier(KeepsScreenOn(isOn: isOn))
    }
}
