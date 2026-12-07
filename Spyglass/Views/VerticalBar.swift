import ObjectiveC
import UIKit

/// Turns off the vertical bar on the iPhone Duo's closed screen, so the tab bar sits
/// along the bottom and the Back button at the top, like on other iPhones. The open
/// screen keeps the vertical bar down its side.
///
/// iOS asks the window's root view controller for `preferredVerticalBarBehavior`
/// (iOS 27.1). SwiftUI's root hosting controller has no setting for it, so the root
/// gets a small subclass that answers. Call `install()` once the window exists and
/// `update()` when the screen changes size.
@MainActor
enum VerticalBar {
    private static let selector = NSSelectorFromString("preferredVerticalBarBehavior")
    /// `UIVerticalBarBehaviorAutomatic` and `UIVerticalBarBehaviorDisabled`.
    nonisolated private static let automatic = 0, disabled = 1

    static func install() {
        guard #available(iOS 27.1, *) else { return }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                if let root = window.rootViewController { adopt(root) }
            }
        }
        update()
    }

    static func update() {
        guard #available(iOS 27.1, *) else { return }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                var controller = window.rootViewController
                while let c = controller {
                    c.setNeedsUpdateOfVerticalBarConfiguration()
                    controller = c.presentedViewController
                }
            }
        }
    }

    /// Folded is anything but the large screen (both size classes regular).
    nonisolated private static func behavior(for controller: UIViewController) -> Int {
        let traits = controller.traitCollection
        let isLarge = traits.horizontalSizeClass == .regular && traits.verticalSizeClass == .regular
        return isLarge ? automatic : disabled
    }

    private static func adopt(_ root: UIViewController) {
        let base: AnyClass = type(of: root)
        let name = "Spyglass_VerticalBar_" + NSStringFromClass(base)
        if NSStringFromClass(base).hasPrefix("Spyglass_VerticalBar_") { return }
        let subclass: AnyClass
        if let existing = NSClassFromString(name) {
            subclass = existing
        } else {
            guard let made = objc_allocateClassPair(base, name, 0) else { return }
            let block: @convention(block) (UIViewController) -> Int = { behavior(for: $0) }
            class_addMethod(made, selector, imp_implementationWithBlock(block), "q@:")
            // Answers itself rather than passing the question to the tab bar inside.
            let childBlock: @convention(block) (UIViewController) -> UIViewController? = { _ in nil }
            class_addMethod(made, NSSelectorFromString("childViewControllerForPreferredVerticalBarBehavior"),
                            imp_implementationWithBlock(childBlock), "@@:")
            // Reports the original class, so nothing else sees the change.
            let classBlock: @convention(block) (AnyObject) -> AnyClass = { _ in base }
            class_addMethod(made, NSSelectorFromString("class"),
                            imp_implementationWithBlock(classBlock), "#@:")
            objc_registerClassPair(made)
            subclass = made
        }
        object_setClass(root, subclass)
    }
}
