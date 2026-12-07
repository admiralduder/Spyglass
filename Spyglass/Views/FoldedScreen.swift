import SwiftUI

extension View {
    /// On the iPhone Duo's closed screen (or another phone-sized one), uses the full
    /// width, even the strip down the side that holds the camera and the Back button,
    /// and moves the clock from that strip into the title row. The open screen is left
    /// as it is: content keeps clear of the strip, and the system clock stays.
    func foldedFullWidth() -> some View {
        modifier(FoldedFullWidth())
    }
}

private struct FoldedFullWidth: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var claim = UUID()

    private var isFolded: Bool { !(horizontalSizeClass == .regular && verticalSizeClass == .regular) }

    func body(content: Content) -> some View {
        content
            .ignoresSafeArea(.container, edges: isFolded ? .horizontal : [])
            .onChange(of: isFolded) { _, folded in StatusBar.hide(folded, for: claim) }
            .onAppear { StatusBar.hide(isFolded, for: claim) }
            .onDisappear { StatusBar.hide(false, for: claim) }
            .toolbar {
                if isFolded {
                    if #available(iOS 26.0, *) {
                        ToolbarItem(placement: .topBarTrailing) { TitleClock() }
                            .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(placement: .topBarTrailing) { TitleClock() }
                    }
                }
            }
    }
}

/// The time, like the system clock, for the title row while the system's is hidden.
private struct TitleClock: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            Text(context.date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                .monospacedDigit()
        }
        .font(.subheadline.weight(.semibold))
        .fixedSize()
    }
}

/// Hides the system clock and Wi-Fi while a screen asks for it. The root view applies
/// it, since a screen inside navigation can't hide the status bar itself.
@MainActor @Observable
final class StatusBar {
    static let shared = StatusBar()
    private var claims: Set<UUID> = []
    var isHidden: Bool { !claims.isEmpty }

    static func hide(_ hidden: Bool, for claim: UUID) {
        if hidden { shared.claims.insert(claim) } else { shared.claims.remove(claim) }
    }
}
