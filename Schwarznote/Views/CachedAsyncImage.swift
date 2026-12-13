//
//  CachedAsyncImage.swift
//  Schwarznote
//
//  High-performance 120Hz-friendly async image loader with:
//  - In-memory NSCache of already-decoded, downsampled NSImages
//  - Background-thread ImageIO thumbnail downsampling (zero main-thread decoding jank)
//  - In-flight request deduplication + shared URLCache disk caching
//

import AppKit
import ImageIO
import SwiftUI

actor ImageDecodeCache {
    static let shared = ImageDecodeCache()

    private let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 360
        c.totalCostLimit = 140 * 1024 * 1024 // ~140 MB decoded image budget
        return c
    }()

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(
            memoryCapacity: 40 * 1024 * 1024,
            diskCapacity: 250 * 1024 * 1024
        )
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.httpMaximumConnectionsPerHost = 8
        return URLSession(configuration: config)
    }()

    private var inFlight: [String: Task<NSImage?, Never>] = [:]
    private var approximateMemoryBytes: Int64 = 0

    nonisolated func cachedSynchronously(url: URL, maxPixelSize: Int) -> NSImage? {
        // NSCache is thread-safe for concurrent reads.
        cache.object(forKey: Self.cacheKey(url: url, maxPixelSize: maxPixelSize))
    }

    func estimatedBytes() -> Int64 {
        let disk = Int64(session.configuration.urlCache?.currentDiskUsage ?? 0)
        let mem = Int64(session.configuration.urlCache?.currentMemoryUsage ?? 0)
        return disk + mem + approximateMemoryBytes
    }

    func clearCache() {
        cache.removeAllObjects()
        approximateMemoryBytes = 0
        session.configuration.urlCache?.removeAllCachedResponses()
        URLCache.shared.removeAllCachedResponses()
    }

    func image(for url: URL, maxPixelSize: Int) async -> NSImage? {
        let key = Self.cacheKey(url: url, maxPixelSize: maxPixelSize)
        if let existing = cache.object(forKey: key) {
            return existing
        }

        let keyStr = key as String
        if let task = inFlight[keyStr] {
            return await task.value
        }

        let task = Task<NSImage?, Never> {
            var request = URLRequest(url: url)
            request.setValue(WebPage.userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("https://www.xiaohongshu.com/", forHTTPHeaderField: "Referer")

            guard let (data, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true
            else { return nil }

            let decoded = await Task.detached(priority: .userInitiated) {
                Self.downsample(data: data, maxPixelSize: maxPixelSize)
            }.value

            if let decoded {
                let cost = Int(decoded.size.width * decoded.size.height * 4)
                cache.setObject(decoded, forKey: key, cost: max(cost, 1))
                approximateMemoryBytes = min(approximateMemoryBytes + Int64(max(cost, 1)), 140 * 1024 * 1024)
            }
            return decoded
        }

        inFlight[keyStr] = task
        let result = await task.value
        inFlight[keyStr] = nil
        return result
    }

    private nonisolated static func cacheKey(url: URL, maxPixelSize: Int) -> NSString {
        "\(url.absoluteString)#\(maxPixelSize)" as NSString
    }

    /// Decodes and downsamples image bytes off the main thread via ImageIO so Metal uploads
    /// pre-decoded pixels at exact display resolution with zero 120Hz frame drops.
    private nonisolated static func downsample(data: Data, maxPixelSize: Int) -> NSImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return NSImage(data: data)
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return NSImage(data: data)
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}

/// Drop-in replacement for SwiftUI `AsyncImage` optimized for smooth 120Hz scrolling grids.
struct CachedAsyncImage<Placeholder: View>: View {
    let url: URL?
    let maxPixelSize: Int
    let contentMode: ContentMode
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var image: NSImage?

    init(
        url: URL?,
        maxPixelSize: Int = 520,
        contentMode: ContentMode = .fill,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.url = url
        self.maxPixelSize = maxPixelSize
        self.contentMode = contentMode
        self.placeholder = placeholder
        if let url, let cached = ImageDecodeCache.shared.cachedSynchronously(url: url, maxPixelSize: maxPixelSize) {
            _image = State(initialValue: cached)
        }
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            guard let url else {
                image = nil
                return
            }
            if let cached = ImageDecodeCache.shared.cachedSynchronously(url: url, maxPixelSize: maxPixelSize) {
                if image !== cached { image = cached }
                return
            }
            let loaded = await ImageDecodeCache.shared.image(for: url, maxPixelSize: maxPixelSize)
            if !Task.isCancelled {
                image = loaded
            }
        }
    }
}
