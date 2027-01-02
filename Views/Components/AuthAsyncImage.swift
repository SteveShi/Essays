import SwiftUI
import Foundation
import CryptoKit
import CoreGraphics
import ImageIO

private final class DecodedCGImageBox: @unchecked Sendable {
    let cgImage: CGImage

    init(_ cgImage: CGImage) {
        self.cgImage = cgImage
    }
}

final class DecodedImageCache: @unchecked Sendable {
    static let shared = DecodedImageCache()

    private let cache: NSCache<NSString, DecodedCGImageBox> = {
        let cache = NSCache<NSString, DecodedCGImageBox>()
        cache.countLimit = 120
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

    func image(forKey key: String) -> CGImage? {
        cache.object(forKey: key as NSString)?.cgImage
    }

    func setImage(_ image: CGImage, forKey key: String) {
        let cost = max(1, image.bytesPerRow * image.height)
        cache.setObject(DecodedCGImageBox(image), forKey: key as NSString, cost: cost)
    }

    func removeAll() {
        cache.removeAllObjects()
    }
}

/// 遵循 MoeMemos 模式的带鉴权图片加载组件。
///
/// 核心优化：
/// 1. 所有磁盘 I/O 与图片下采样解码均在后台线程执行，防止主线程卡死。
/// 2. 命中进程内 NSCache 时首帧直接渲染，消除时间轴回滚时的占位闪烁。
struct AuthAsyncImage<Content: View, Placeholder: View>: View {
    let urls: [URL]
    let targetPixelSize: CGSize?
    let content: (Image) -> Content
    let placeholder: () -> Placeholder

    private let cacheKey: String

    @State private var decodedImage: CGImage?
    @State private var fallbackLocalURL: URL?
    @State private var hasFailed = false

    init(
        url: URL?,
        targetPixelSize: CGSize? = nil,
        @ViewBuilder content: @escaping (Image) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        let resolved = url.map { [$0] } ?? []
        let key = Self.makeCacheKey(urls: resolved, targetPixelSize: targetPixelSize)
        self.urls = resolved
        self.targetPixelSize = targetPixelSize
        self.content = content
        self.placeholder = placeholder
        self.cacheKey = key
        self._decodedImage = State(initialValue: DecodedImageCache.shared.image(forKey: key))
    }

    init(
        urls: [URL],
        targetPixelSize: CGSize? = nil,
        @ViewBuilder content: @escaping (Image) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        let key = Self.makeCacheKey(urls: urls, targetPixelSize: targetPixelSize)
        self.urls = urls
        self.targetPixelSize = targetPixelSize
        self.content = content
        self.placeholder = placeholder
        self.cacheKey = key
        self._decodedImage = State(initialValue: DecodedImageCache.shared.image(forKey: key))
    }

    var body: some View {
        Group {
            if let decodedImage {
                content(Image(decorative: decodedImage, scale: 1.0))
            } else if let fallbackLocalURL {
                AsyncImage(url: fallbackLocalURL) { phase in
                    switch phase {
                    case .success(let image):
                        content(image)
                    case .failure:
                        placeholder()
                            .onAppear { hasFailed = true }
                    case .empty:
                        placeholder()
                    @unknown default:
                        placeholder()
                    }
                }
            } else if hasFailed {
                placeholder()
            } else {
                placeholder()
                    .task(id: cacheKey) {
                        await loadImage()
                    }
            }
        }
    }

    private func loadImage() async {
        if let cached = DecodedImageCache.shared.image(forKey: cacheKey) {
            self.decodedImage = cached
            return
        }

        guard !urls.isEmpty else {
            self.hasFailed = true
            return
        }

        // 本地分片加密附件：纯内存解码，绝不写入公共磁盘图片缓存目录
        if let vaultURL = urls.first(where: { $0.scheme?.lowercased() == Attachment.vaultBlobScheme }) {
            let pathComponents = vaultURL.pathComponents.filter { $0 != "/" }
            if let sha256 = pathComponents.first, !sha256.isEmpty,
               let rawData = await MainActor.run(body: { VaultSessionManager.shared.readBlobData(sha256: sha256) }) {
                let ext = vaultURL.pathExtension.lowercased()
                if ext == "gif" || ext == "svg" {
                    let filename = pathComponents.dropFirst().first ?? "attachment.\(ext)"
                    if let ephemeralURL = await MainActor.run(body: {
                        VaultSessionManager.shared.materializePreviewFile(sha256: sha256, filename: filename)
                    }) {
                        self.fallbackLocalURL = ephemeralURL
                        return
                    }
                }
                let maxPixelDimension = Self.maxPixelDimension(from: targetPixelSize)
                if let cgImage = await ImageStorageHelper.shared.decodeCGImage(
                    from: rawData,
                    maxPixelSize: maxPixelDimension
                ) {
                    DecodedImageCache.shared.setImage(cgImage, forKey: cacheKey)
                    self.decodedImage = cgImage
                    return
                }
            }
            self.hasFailed = true
            return
        }

        guard let localURL = await ImageStorageHelper.shared.ensureLocalImage(for: urls) else {
            self.hasFailed = true
            return
        }

        let ext = localURL.pathExtension.lowercased()
        if ext == "gif" || ext == "svg" {
            self.fallbackLocalURL = localURL
            return
        }

        let maxPixelDimension = Self.maxPixelDimension(from: targetPixelSize)
        if let cgImage = await ImageStorageHelper.shared.decodeCGImage(
            from: localURL,
            maxPixelSize: maxPixelDimension
        ) {
            DecodedImageCache.shared.setImage(cgImage, forKey: cacheKey)
            self.decodedImage = cgImage
        } else {
            self.fallbackLocalURL = localURL
        }
    }

    private static func maxPixelDimension(from size: CGSize?) -> Int? {
        guard let size else { return nil }
        let dimension = Int(ceil(max(size.width, size.height)))
        return dimension > 0 ? dimension : nil
    }

    private static func makeCacheKey(urls: [URL], targetPixelSize: CGSize?) -> String {
        let joined = urls.map(\.absoluteString).joined(separator: "|")
        if let maxDim = maxPixelDimension(from: targetPixelSize) {
            return "\(joined)#\(maxDim)"
        }
        return joined
    }
}

private final class SameOriginRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        var redirectedRequest = request
        if let originalURL = task.originalRequest?.url,
           let nextURL = redirectedRequest.url,
           !ImageStorageHelper.isSameOrigin(originalURL, as: nextURL.absoluteString) {
            redirectedRequest.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        completionHandler(redirectedRequest)
    }
}

/// 专门用于磁盘 I/O 的单例助手，确保不占用主线程
actor ImageStorageHelper {
    static let shared = ImageStorageHelper()

    private static let maxImageBytes: Int64 = 25 * 1024 * 1024
    private static let maxCacheBytes: Int64 = 200 * 1024 * 1024
    private static let allowedExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "bmp", "tiff", "avif"
    ]

    private static let imageSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.tlsMinimumSupportedProtocolVersion = .TLSv12
        return URLSession(
            configuration: config,
            delegate: SameOriginRedirectDelegate(),
            delegateQueue: nil
        )
    }()

    private let cacheDir: URL

    private init() {
        let caches = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask
        ).first!
        self.cacheDir =
            caches
            .appendingPathComponent("Essays", isDirectory: true)
            .appendingPathComponent("Caches", isDirectory: true)
            .appendingPathComponent("Images", isDirectory: true)
        
        // 初始确保目录存在
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    nonisolated static func isSameOrigin(_ url: URL, as serverURLString: String) -> Bool {
        let trimmed = serverURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let normalizedServerString: String
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            normalizedServerString = trimmed
        } else {
            normalizedServerString = "https://" + trimmed
        }
        guard let serverURL = URL(string: normalizedServerString),
              let lhsScheme = url.scheme?.lowercased(),
              let rhsScheme = serverURL.scheme?.lowercased(),
              (lhsScheme == "http" || lhsScheme == "https"),
              lhsScheme == rhsScheme,
              let lhsHost = url.host?.lowercased(),
              let rhsHost = serverURL.host?.lowercased(),
              lhsHost == rhsHost else {
            return false
        }
        let defaultPort = lhsScheme == "https" ? 443 : 80
        return (url.port ?? defaultPort) == (serverURL.port ?? defaultPort)
    }

    func clearCache() {
        DecodedImageCache.shared.removeAll()
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: cacheDir,
            includingPropertiesForKeys: nil
        ) else {
            return
        }
        for file in files {
            try? FileManager.default.removeItem(at: file)
        }
    }

    nonisolated static func decodeCGImageSync(from url: URL, maxPixelSize: Int?) -> CGImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }

        if let maxPixelSize, maxPixelSize > 0 {
            let thumbnailOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) {
                return thumbnail
            }
        }

        let fullOptions: [CFString: Any] = [
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateImageAtIndex(source, 0, fullOptions as CFDictionary)
    }

    nonisolated static func decodeCGImageSync(from data: Data, maxPixelSize: Int?) -> CGImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }

        if let maxPixelSize, maxPixelSize > 0 {
            let thumbnailOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) {
                return thumbnail
            }
        }

        let fullOptions: [CFString: Any] = [
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateImageAtIndex(source, 0, fullOptions as CFDictionary)
    }

    func decodeCGImage(from data: Data, maxPixelSize: Int?) async -> CGImage? {
        await Task.detached(priority: .userInitiated) {
            Self.decodeCGImageSync(from: data, maxPixelSize: maxPixelSize)
        }.value
    }

    func decodeCGImage(from url: URL, maxPixelSize: Int?) async -> CGImage? {
        await Task.detached(priority: .userInitiated) {
            Self.decodeCGImageSync(from: url, maxPixelSize: maxPixelSize)
        }.value
    }

    func ensureLocalImage(for urls: [URL]) async -> URL? {
        // 优先处理本地加密分片附件（写入 0600 临时预览目录，锁定时销毁）
        if let vaultURL = urls.first(where: { $0.scheme?.lowercased() == Attachment.vaultBlobScheme }) {
            let pathComponents = vaultURL.pathComponents.filter { $0 != "/" }
            if let sha256 = pathComponents.first, !sha256.isEmpty {
                let filename = pathComponents.dropFirst().first ?? "attachment.png"
                return await MainActor.run {
                    VaultSessionManager.shared.materializePreviewFile(sha256: sha256, filename: filename)
                }
            }
        }

        let (activeServerURL, activeToken) = await MainActor.run {
            (
                AccountManager.shared.activeAccount?.serverURL ?? "",
                AccountManager.shared.activeAccessToken ?? ""
            )
        }
        let cacheRootPrefix = cacheDir.standardizedFileURL.path + "/"

        for url in urls {
            // 仅放行位于受控缓存目录内的本地文件，阻断任意 file:// 读取
            if url.isFileURL {
                if url.standardizedFileURL.path.hasPrefix(cacheRootPrefix) {
                    return url
                }
                continue
            }

            // 只处理标准的 http / https 网络连接，忽略非法 URL 或相对路径
            guard let scheme = url.scheme?.lowercased(), (scheme == "http" || scheme == "https") else {
                continue
            }

            // 检查磁盘缓存（确定性 SHA256 键 + 扩展名白名单）
            let rawExt = url.pathExtension.lowercased()
            let ext = Self.allowedExtensions.contains(rawExt) ? rawExt : "png"
            let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
            let hexName = digest.map { String(format: "%02x", $0) }.joined()
            let localFile = cacheDir.appendingPathComponent("\(hexName).\(ext)")
            
            if FileManager.default.fileExists(atPath: localFile.path) {
                return localFile
            }

            var request = URLRequest(url: url)
            request.timeoutInterval = 15

            let sameOrigin = Self.isSameOrigin(url, as: activeServerURL)
            if sameOrigin, !activeToken.isEmpty {
                request.setValue("Bearer \(activeToken)", forHTTPHeaderField: "Authorization")
            }

            do {
                let (asyncBytes, response) = try await Self.imageSession.bytes(for: request)
                guard let httpResponse = response as? HTTPURLResponse,
                      (200...299).contains(httpResponse.statusCode)
                else {
                    continue
                }

                if httpResponse.expectedContentLength > Self.maxImageBytes {
                    continue
                }

                let mimeType = httpResponse.value(forHTTPHeaderField: "Content-Type")?
                    .split(separator: ";")
                    .first?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                let isValidMIME: Bool
                if let mimeType, mimeType.hasPrefix("image/") {
                    isValidMIME = true
                } else if sameOrigin, (mimeType == nil || mimeType == "application/octet-stream") {
                    isValidMIME = true
                } else {
                    isValidMIME = false
                }
                guard isValidMIME else { continue }

                var data = Data()
                if httpResponse.expectedContentLength > 0 {
                    data.reserveCapacity(Int(min(httpResponse.expectedContentLength, Self.maxImageBytes)))
                }
                var exceededLimit = false
                for try await byte in asyncBytes {
                    data.append(byte)
                    if Int64(data.count) > Self.maxImageBytes {
                        exceededLimit = true
                        break
                    }
                }
                if exceededLimit || data.isEmpty {
                    continue
                }

                try data.write(to: localFile, options: .atomic)
                pruneCacheIfNeeded()
                return localFile
            } catch {
                continue
            }
        }
        return nil
    }

    private func pruneCacheIfNeeded() {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .contentAccessDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: cacheDir,
            includingPropertiesForKeys: Array(keys)
        ) else {
            return
        }

        var entries: [(url: URL, size: Int64, date: Date)] = []
        var totalSize: Int64 = 0
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: keys),
                  let size = values.fileSize else {
                continue
            }
            let date = values.contentAccessDate ?? values.contentModificationDate ?? .distantPast
            let size64 = Int64(size)
            totalSize += size64
            entries.append((url, size64, date))
        }

        guard totalSize > Self.maxCacheBytes else { return }
        entries.sort { $0.date < $1.date }
        for entry in entries {
            try? FileManager.default.removeItem(at: entry.url)
            totalSize -= entry.size
            if totalSize <= Self.maxCacheBytes {
                break
            }
        }
    }
}
