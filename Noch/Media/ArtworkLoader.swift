import AppKit
import ImageIO

@MainActor
final class ArtworkLoader {
    private let cache = NSCache<NSURL, NSImage>()
    init() { cache.countLimit = 24; cache.totalCostLimit = 12 * 1024 * 1024 }

    nonisolated static func isAllowed(_ url: URL, origin: URL? = nil) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased(),
              !host.contains(":"), host.contains("."), !host.hasSuffix(".local"),
              !host.hasSuffix(".localhost"), host != "localhost",
              host.range(of: #"^[0-9.]+$"#, options: .regularExpression) == nil else { return false }
        let providers = ["googleusercontent.com", "ggpht.com", "ytimg.com", "music.youtube.com",
                         "scdn.co", "mzstatic.com", "sndcdn.com", "dzcdn.net", "tidal.com", "m.media-amazon.com"]
        if providers.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return true }
        return origin?.scheme == "https" && origin?.host?.lowercased() == host
    }

    func load(_ url: URL, origin: URL? = nil) async -> NSImage? {
        guard Self.isAllowed(url, origin: origin) else { return nil }
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        let worker = Task.detached(priority: .utility) { await Self.download(url) }
        let decoded = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled, let decoded, let image = NSImage(data: decoded) else { return nil }
        cache.setObject(image, forKey: url as NSURL, cost: 256 * 256 * 4)
        return image
    }

    nonisolated private static func download(_ url: URL) async -> Data? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration, delegate: ArtworkRedirectPolicy(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, response) = try await session.bytes(from: url)
            guard let response = response as? HTTPURLResponse, response.statusCode == 200,
                  response.expectedContentLength <= 2 * 1024 * 1024,
                  response.mimeType?.hasPrefix("image/") == true else { return nil }
            var data = Data()
            for try await byte in bytes {
                guard !Task.isCancelled, data.count < 2 * 1024 * 1024 else { return nil }
                data.append(byte)
            }
            return decode(data)
        } catch { return nil }
    }
    func load(data: Data) async -> NSImage? {
        let worker = Task.detached(priority: .utility) { Self.decode(data) }
        let decoded = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled, let decoded else { return nil }
        return NSImage(data: decoded)
    }

    nonisolated private static func decode(_ data: Data) -> Data? {
        guard data.count <= 2 * 1024 * 1024 else { return nil }
        guard !Task.isCancelled, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 4096, height <= 4096,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 256,
                kCGImageSourceCreateThumbnailWithTransform: true
              ] as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

}

private final class ArtworkRedirectPolicy: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
