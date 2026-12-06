import SwiftUI
import UIKit

/// Tells iOS which orientations the app allows right now.
final class AppDelegate: NSObject, UIApplicationDelegate {
    // TODO: Modernization - Consider adopting `prefersInterfaceOrientationLocked` (iOS 26+)
    // as the modern replacement for orientation locking via `supportedInterfaceOrientations`.
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Orientation.supported(in: window)
    }
}

/// On a phone-sized screen the app stays in portrait and only full-screen video
/// turns with the phone. On a large screen, like the iPhone Duo open or an iPad,
/// everything turns freely.
@MainActor
enum Orientation {
    static private(set) var allowed: UIInterfaceOrientationMask = .portrait

    /// True when the screen has room both ways, like the iPhone Duo open.
    static func isLargeScreen(_ traits: UITraitCollection) -> Bool {
        traits.horizontalSizeClass == .regular && traits.verticalSizeClass == .regular
    }

    static func supported(in window: UIWindow?) -> UIInterfaceOrientationMask {
        if let window, isLargeScreen(window.traitCollection) { return .all }
        return allowed
    }

    /// Called as full screen opens (true) and closes (false).
    static func allowRotation(_ on: Bool) {
        allowed = on ? .allButUpsideDown : .portrait
        let target: UIInterfaceOrientationMask?
        if !on {
            target = .portrait
        } else {
            // The screen turns the opposite way to the device.
            switch UIDevice.current.orientation {
            case .landscapeLeft: target = .landscapeRight
            case .landscapeRight: target = .landscapeLeft
            default: target = nil
            }
        }
        update(turningTo: target)
    }

    /// Called when the screen changes between phone-sized and large, as when the
    /// iPhone Duo folds or unfolds, so a folded phone goes back to portrait.
    static func screenSizeChanged() {
        update(turningTo: allowed == .portrait ? .portrait : nil)
    }

    private static func update(turningTo target: UIInterfaceOrientationMask?) {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).first else { return }
        var controller = scene.keyWindow?.rootViewController
        while let c = controller {
            c.setNeedsUpdateOfSupportedInterfaceOrientations()
            controller = c.presentedViewController
        }
        // A large screen turns freely, so it is never forced round.
        guard let target, !isLargeScreen(scene.traitCollection) else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { _ in }
    }
}

/// Which way the phone is held, even while the screen is locked to portrait.
@MainActor @Observable
final class DeviceOrientation {
    static let shared = DeviceOrientation()
    private(set) var isLandscape = false

    private init() {
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        NotificationCenter.default.addObserver(
            forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        update()
    }

    private func update() {
        let o = UIDevice.current.orientation
        // Flat and upside down keep the last value.
        if o.isLandscape {
            isLandscape = true
        } else if o == .portrait {
            isLandscape = false
        }
    }
}

/// Opens full screen when the phone is turned sideways on this screen, and closes
/// it again when turned back upright (if turning is what opened it).
/// Not on a large screen, which turns freely instead.
private struct FullScreenOnLandscape: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Binding var isPresented: Bool
    let isEnabled: Bool
    @State private var isVisible = false
    @State private var openedByTurning = false

    func body(content: Content) -> some View {
        content
            .onAppear { isVisible = true }
            .onDisappear { isVisible = false }
            .onChange(of: DeviceOrientation.shared.isLandscape) { _, landscape in
                if landscape {
                    let isLargeScreen = horizontalSizeClass == .regular && verticalSizeClass == .regular
                    guard isEnabled, isVisible, !isPresented, !isLargeScreen else { return }
                    openedByTurning = true
                    // Appear at once rather than sliding up, so the only motion
                    // is the screen spinning round to landscape.
                    var instant = Transaction()
                    instant.disablesAnimations = true
                    withTransaction(instant) { isPresented = true }
                } else if openedByTurning && isPresented {
                    // Let full screen spin round to portrait first, then close it
                    // at once rather than sliding it away.
                    Task {
                        try? await Task.sleep(for: .milliseconds(400))
                        guard !DeviceOrientation.shared.isLandscape, isPresented else { return }
                        var instant = Transaction()
                        instant.disablesAnimations = true
                        withTransaction(instant) { isPresented = false }
                    }
                }
            }
            .onChange(of: isPresented) { _, shown in
                if !shown { openedByTurning = false }
            }
    }
}

extension View {
    func fullScreenOnLandscape(_ isPresented: Binding<Bool>, isEnabled: Bool = true) -> some View {
        modifier(FullScreenOnLandscape(isPresented: isPresented, isEnabled: isEnabled))
    }
}
