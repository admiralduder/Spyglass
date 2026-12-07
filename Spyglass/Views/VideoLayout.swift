import SwiftUI

/// A camera screen's layout: the video and its controls on top of the rest on a
/// phone-sized screen, or beside it when the space is clearly wider than tall,
/// like the iPhone Duo open. Switching between the two keeps the video playing.
struct VideoLayout<Video: View, Rest: View>: View {
    /// False when there's nothing to show beside the video, so it keeps the full width.
    var showsRest = true
    @ViewBuilder var video: Video
    @ViewBuilder var rest: Rest

    /// The video column needs this much for its controls bar to fit.
    private let minVideoWidth: CGFloat = 520

    var body: some View {
        // Decides from the space on offer, never from the content's own size, so the
        // choice can't hold itself in place when the screen gets smaller.
        GeometryReader { proxy in
            let size = proxy.size
            let isWide = showsRest && size.width >= 820 && size.width > size.height * 1.2
            let layout = isWide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 0))
                : AnyLayout(VStackLayout(spacing: 0))
            layout {
                VStack(spacing: 0) { video }
                    .frame(maxWidth: .infinity, maxHeight: isWide ? .infinity : nil, alignment: .top)
                    // Stacked, the video takes the height its width needs before the rest.
                    .layoutPriority(isWide ? 0 : 1)
                if isWide { Divider() }
                VStack(spacing: 0) { rest }
                    .frame(width: isWide ? min(max(300, size.width * 0.36), size.width - minVideoWidth) : nil)
                    .frame(maxHeight: .infinity)
            }
            .frame(width: size.width, height: size.height)
        }
        .foldedFullWidth()
    }
}
