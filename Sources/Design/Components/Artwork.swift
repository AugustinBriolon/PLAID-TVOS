import SwiftUI

/// Remote image filling its frame, loaded and downsampled off the main thread (see `ImagePipeline`).
struct RemoteImage: View {
    let url: URL?
    /// Longest side, in pixels, the image is decoded to. Callers pass the displayed size times the screen scale.
    var maxPixel: CGFloat = 800
    var placeholderSymbol = "film"
    /// Backdrops draw their own base layer: no placeholder tint while loading.
    var showsPlaceholder = true
    /// Posters fill the frame; brand logos must fit or TMDB PNGs get cropped into mush.
    var contentMode: ContentMode = .fill

    /// The image and the URL it was loaded for: a recycled cell must never show the previous title's artwork.
    @State private var loaded: (url: URL, image: UIImage)?
    @State private var failed = false

    /// Seconds before each new try of an image that could not be fetched; the last value repeats.
    static let retryDelays: [Double] = [2, 5, 15, 30]

    static func retryDelay(afterFailure count: Int) -> Double {
        retryDelays[min(max(count, 1), retryDelays.count) - 1]
    }

    private var image: UIImage? {
        if let loaded, loaded.url == url { return loaded.image }
        return cachedImage
    }

    var body: some View {
        ZStack {
            if showsPlaceholder { Theme.Palette.surface }
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
            } else if url == nil || failed, showsPlaceholder {
                // No artwork at all, or none yet: a symbol, never an anonymous grey tile.
                Image(systemName: placeholderSymbol)
                    .font(.system(size: 40))
                    .foregroundStyle(Theme.Palette.textTertiary)
            }
        }
        .task(id: url) { await load() }
    }

    private var cachedImage: UIImage? {
        url.flatMap { ImagePipeline.shared.cached($0, maxPixel: maxPixel) }
    }

    /// Keeps trying while the view is on screen: a tile that failed on a bad connection fills in by itself
    /// when the network is back, instead of staying empty until the page is reopened.
    private func load() async {
        failed = false
        guard let url else { loaded = nil; return }
        if cachedImage != nil { return }
        var failures = 0
        while !Task.isCancelled {
            switch await ImagePipeline.shared.load(url, maxPixel: maxPixel) {
            case .image(let image):
                guard !Task.isCancelled else { return }
                failed = false
                withAnimation(Theme.Motion.fade) { loaded = (url, image) }
                return
            case .missing:
                failed = true
                return
            case .unavailable:
                failed = true
                failures += 1
                try? await Task.sleep(for: .seconds(Self.retryDelay(afterFailure: failures)))
            }
        }
    }
}

/// Title artwork (logo) with a text fallback when the logo is missing.
/// Loaded through `ImagePipeline` like every other image: decoded off the main thread at display
/// size and kept in the memory cache, so a logo seen once appears at once the next time.
struct LogoTitle: View {
    let name: String
    let logoURL: URL?
    var maxSize = Theme.Layout.logoSize
    var font = Theme.Typography.billboardTitle

    @State private var logo: UIImage?
    @State private var failed = false

    private var maxPixel: CGFloat { maxSize.width * Theme.pixelScale }
    private var cached: UIImage? { logoURL.flatMap { ImagePipeline.shared.cached($0, maxPixel: maxPixel) } }

    var body: some View {
        Group {
            if let logo = logo ?? cached {
                Image(uiImage: logo).resizable().scaledToFit()
                    .frame(maxWidth: maxSize.width, maxHeight: maxSize.height, alignment: .bottomLeading)
                    // Thin light halo keeps dark logos readable on dark backdrops.
                    .shadow(color: .white.opacity(0.35), radius: 1)
                    .shadow(color: .black.opacity(0.6), radius: 12)
            } else if logoURL != nil, !failed {
                // Holds the logo's place while it loads, so the text below does not jump.
                Color.clear.frame(width: maxSize.width, height: maxSize.height / 2)
            } else {
                Text(name)
                    .font(font)
                    .tracking(Theme.Typography.displayTracking)
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .lineLimit(2)
                    .shadow(color: .black.opacity(0.7), radius: 10, y: 4)
            }
        }
        .accessibilityLabel(name)
        .task(id: logoURL) { await load() }
    }

    private func load() async {
        logo = nil
        failed = false
        guard let logoURL, cached == nil else { return }
        let loaded = await ImagePipeline.shared.image(for: logoURL, maxPixel: maxPixel)
        guard !Task.isCancelled else { return }
        if let loaded {
            withAnimation(Theme.Motion.fade) { logo = loaded }
        } else {
            failed = true
        }
    }
}
