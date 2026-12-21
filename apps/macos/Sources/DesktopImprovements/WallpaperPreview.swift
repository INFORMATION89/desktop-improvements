import AppKit
import ImageIO
import SwiftUI

/// Large preview of the picture currently applied.
struct WallpaperPreview: View {
    let path: String?
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(
                cornerRadius: Metrics.wallpaperPreviewCorner,
                style: .continuous
            )
            .fill(.quaternary)

            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Label("No wallpaper applied yet", systemImage: "photo")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Metrics.wallpaperPreviewHeight)
        .clipShape(
            RoundedRectangle(
                cornerRadius: Metrics.wallpaperPreviewCorner,
                style: .continuous
            )
        )
        .accessibilityLabel("Wallpaper preview")
        .task(id: path) {
            guard let path else {
                image = nil
                return
            }
            // Decode off the main thread; rapid clicks replace this task.
            let loaded = await Task.detached(priority: .userInitiated) {
                WallpaperImage.thumbnail(
                    at: path,
                    maxPixelSize: Metrics.wallpaperPreviewPixelSize
                )
            }.value
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}

struct WallpaperCarouselItem: Identifiable, Equatable {
    let path: String
    let label: String

    var id: String { path }
}

/// Horizontal strip of recent and upcoming pictures. Selecting one applies it.
struct WallpaperCarousel: View {
    let items: [WallpaperCarouselItem]
    let onSelect: (String) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: Metrics.spacingS) {
                ForEach(items) { item in
                    Button {
                        onSelect(item.path)
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            thumbnail(item.path)
                            Text(item.label)
                                .font(.caption2)
                                .padding(.horizontal, Metrics.spacingXS)
                                .padding(.vertical, Metrics.spacingXS)
                                .background(.regularMaterial, in: Capsule())
                                .padding(Metrics.spacingXS)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(item.label) wallpaper")
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .frame(height: Metrics.carouselThumbHeight)
    }

    @ViewBuilder
    private func thumbnail(_ path: String) -> some View {
        if let image = WallpaperImage.thumbnail(
            at: path,
            maxPixelSize: Metrics.carouselPixelSize
        ) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(
                    width: Metrics.carouselThumbWidth,
                    height: Metrics.carouselThumbHeight
                )
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: Metrics.carouselCorner,
                        style: .continuous
                    )
                )
        } else {
            RoundedRectangle(
                cornerRadius: Metrics.carouselCorner,
                style: .continuous
            )
            .fill(.quaternary)
            .frame(
                width: Metrics.carouselThumbWidth,
                height: Metrics.carouselThumbHeight
            )
            .overlay {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Downsampled, cached wallpaper images. A 6K picture should never be loaded
/// at full size just to draw a 120 pt thumbnail.
private enum WallpaperImage {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 32
        return cache
    }()

    static func thumbnail(at path: String, maxPixelSize: Int) -> NSImage? {
        let key = "\(path)#\(maxPixelSize)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let source = CGImageSourceCreateWithURL(
            URL(fileURLWithPath: path) as CFURL,
            nil
        ) else { return nil }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(
            source,
            0,
            options as CFDictionary
        ) else { return nil }

        let nsImage = NSImage(
            cgImage: image,
            size: NSSize(width: image.width, height: image.height)
        )
        cache.setObject(nsImage, forKey: key)
        return nsImage
    }
}
