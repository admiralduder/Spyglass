import SwiftUI

/// Black full-screen viewer for a camera. The rest of the app stays in portrait;
/// this turns with the phone.
/// Tap the picture to show or hide the controls; pinch to zoom.
struct FullScreenCamera<Content: View, Controls: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @ViewBuilder var content: () -> Content
    @ViewBuilder var controls: () -> Controls

    @State private var showsControls = true
    /// Zoomed video fills the whole screen, not just the video's own area.
    @State private var zoom = ZoomModel()

    private var isLandscape: Bool { verticalSizeClass == .compact }

    private var closeButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark")
                .font(.body.weight(.semibold))
                .frame(width: 40, height: 40)
                .background(.black.opacity(0.55), in: Circle())
                .foregroundStyle(.white)
        }
        .accessibilityLabel("Close")
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .zoomViewport(zoom)
                .ignoresSafeArea()
                .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { showsControls.toggle() } }

            if showsControls {
                VStack(spacing: 0) {
                    HStack {
                        closeButton
                        Spacer()
                    }
                    Spacer()
                    controls()
                }
                .padding([.horizontal, .top])
                // In landscape the controls sit close to the bottom edge, below the
                // home indicator's space, so they cover less of the video.
                .padding(.bottom, isLandscape ? 8 : 16)
                .ignoresSafeArea(.container, edges: isLandscape ? .bottom : [])
                .transition(.opacity)
            }
        }
        // Controls are always light-on-dark here, whatever the app's appearance.
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear { Orientation.allowRotation(true) }
        .onDisappear { Orientation.allowRotation(false) }
    }
}

/// The small button in the corner of a camera picture that opens full screen.
struct FullScreenButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.subheadline.weight(.semibold))
                .frame(width: 34, height: 34)
                .background(.black.opacity(0.55), in: Circle())
                .foregroundStyle(.white)
        }
        .accessibilityLabel("Full Screen")
    }
}
