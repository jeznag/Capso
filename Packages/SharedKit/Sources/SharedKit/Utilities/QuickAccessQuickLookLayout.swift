import CoreGraphics

/// Space on a Quick Access card shows that screenshot large, Quick Look style.
public enum QuickAccessQuickLookLayout {
    /// Large enough to read, with the desktop still visible around it.
    public static let screenFraction: CGFloat = 0.8

    /// The image fitted to `screenFraction` of the visible frame, centred on it.
    public static func frame(imagePixelSize: CGSize, visibleFrame: CGRect) -> CGRect {
        let size = QuickAccessPreviewGeometry.contentSize(
            imagePixelSize: imagePixelSize,
            availableSize: visibleFrame.size,
            maxViewportFraction: screenFraction
        )
        return CGRect(
            x: (visibleFrame.midX - size.width / 2).rounded(.down),
            y: (visibleFrame.midY - size.height / 2).rounded(.down),
            width: size.width,
            height: size.height
        )
    }

    /// The card an arrow key moves the preview to; it stops at either end of the stack.
    public static func index(movingFrom current: Int, by step: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(max(current + step, 0), count - 1)
    }
}
