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
    @EnvironmentObject private var app: AppState
    let items: [WallpaperCarouselItem]
    let slot: String?
    let onSelect: (String) -> Void

    @FocusState private var isFocused: Bool
    @State private var highlighted = 0

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: Metrics.spacingS) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    Button {
                        highlighted = index
                        onSelect(item.path)
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            WallpaperThumbnail(path: item.path)
                            Text(item.label)
                                .font(.caption2)
                                .padding(.horizontal, Metrics.spacingXS)
                                .padding(.vertical, Metrics.spacingXS)
                                .background(.regularMaterial, in: Capsule())
                                .padding(Metrics.spacingXS)
                        }
                        .overlay {
                            if isFocused && index == highlighted {
                                RoundedRectangle(
                                    cornerRadius: Metrics.carouselCorner,
                                    style: .continuous
                                )
                                .stroke(Color.accentColor, lineWidth: 2)
                            }
                        }
                        .overlay(alignment: .topTrailing) {
                            if item.label == "Current", let slot {
                                Text(slot == "dark" ? "Dark" : "Light")
                                    .font(.caption2)
                                    .padding(.horizontal, Metrics.spacingS)
                                    .padding(.vertical, Metrics.spacingXS)
                                    .background(.regularMaterial, in: Capsule())
                                    .padding(Metrics.spacingXS)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(item.label) wallpaper")
                    .contextMenu {
                        Button("Reveal in Finder") {
                            app.wallpaper.reveal(path: item.path)
                        }
                        Button("Copy Path") {
                            app.wallpaper.copyPath(item.path)
                        }
                        if item.label != "Current" {
                            Divider()
                            Button("Remove from History", role: .destructive) {
                                app.wallpaper.removeFromHistory(path: item.path)
                            }
                        }
                    }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .frame(height: Metrics.carouselThumbHeight)
        .focusable()
        .focused($isFocused)
        .onMoveCommand { direction in
            switch direction {
            case .left:
                highlighted = max(0, highlighted - 1)
            case .right:
                highlighted = min(items.count - 1, highlighted + 1)
            default:
                break
            }
        }
        .onKeyPress(.return) {
            guard items.indices.contains(highlighted) else { return .ignored }
            onSelect(items[highlighted].path)
            return .handled
        }
    }

}

private struct WallpaperThumbnail: View {
    let path: String
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                RoundedRectangle(
                    cornerRadius: Metrics.carouselCorner,
                    style: .continuous
                )
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            }
        }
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
        .task(id: path) {
            let loaded = await Task.detached(priority: .userInitiated) {
                WallpaperImage.thumbnail(
                    at: path,
                    maxPixelSize: Metrics.carouselPixelSize
                )
            }.value
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}
struct WallpaperQuickLook: View {
    let path: String
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: Metrics.spacingM) {
            if let image = WallpaperImage.thumbnail(
                at: path,
                maxPixelSize: Metrics.quickLookPixelSize
            ) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Label("Picture unavailable", systemImage: "photo")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text(URL(fileURLWithPath: path).lastPathComponent)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done") {
                    onClose()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Metrics.spacingL)
        .frame(minWidth: Metrics.quickLookWidth, minHeight: Metrics.quickLookHeight)
    }
}

/// Downsampled, cached wallpaper images. A 6K picture should never be loaded
/// at full size just to draw a 120 pt thumbnail.
enum WallpaperImage {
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
