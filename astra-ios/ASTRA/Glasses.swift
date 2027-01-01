import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

@MainActor
final class Glasses {
    private var session: URLSession?

    func start(address: String, onFrame: @escaping (CGImage) -> Void, onError: @escaping (String) -> Void) {
        stop()
        guard let url = CameraAddress.url(from: address) else {
            onError("Введите локальный адрес JPEG-камеры, например http://192.168.4.1/capture.")
            return
        }

        let reader = SnapshotReader { [weak self] source, image in
            guard let self, self.session === source else { return }
            guard let image else {
                self.stop()
                onError("Не удалось получить JPEG. Проверьте адрес, Wi-Fi и доступ к локальной сети.")
                return
            }
            onFrame(image)
            // Never request another frame until the UI has consumed this one.
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(60)) { [weak self, weak source] in
                guard let source, self?.session === source else { return }
                source.dataTask(with: url).resume()
            }
        }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.connectionProxyDictionary = [:]
        config.allowsCellularAccess = false
        config.waitsForConnectivity = true
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 10
        config.httpAdditionalHeaders = ["Accept": "image/jpeg", "Accept-Encoding": "identity"]
        let source = URLSession(configuration: config, delegate: reader, delegateQueue: nil)
        session = source
        source.dataTask(with: url).resume()
    }

    func stop() {
        session?.invalidateAndCancel()
        session = nil
    }

    deinit { session?.invalidateAndCancel() }
}

// URLSession owns a serial delegate queue. Only that queue touches the byte buffer.
private nonisolated final class SnapshotReader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let limit = 4 * 1024 * 1024
    private var data = Data()
    private let deliver: @MainActor (URLSession, CGImage?) -> Void

    init(deliver: @escaping @MainActor (URLSession, CGImage?) -> Void) {
        self.deliver = deliver
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let trust = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
        completionHandler(trust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let valid = (response as? HTTPURLResponse)?.statusCode == 200
            && response.mimeType == "image/jpeg" && response.expectedContentLength <= Int64(limit)
        completionHandler(valid ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        // Content-Length may be absent or wrong.
        guard chunk.count <= limit - data.count else {
            dataTask.cancel()
            return
        }
        data.append(chunk)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let image = error == nil ? decode() : nil
        data = Data()
        DispatchQueue.main.async { [deliver] in deliver(session, image) }
    }

    private func decode() -> CGImage? {
        guard data.starts(with: [0xff, 0xd8, 0xff]),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.jpeg.identifier,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...4096).contains(width), (1...4096).contains(height),
              width * height <= 12_600_000 else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
