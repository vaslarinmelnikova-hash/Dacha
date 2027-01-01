import AVFoundation
import CoreImage
import Foundation

@MainActor
final class Camera {
    private let queue = DispatchQueue(label: "astra.camera", qos: .userInitiated, autoreleaseFrequency: .workItem)
    private var stream: CameraStream?
    private var pendingStart: DispatchWorkItem?

    func start(front: Bool, onFrame: @escaping (CGImage) -> Void, onError: @escaping (String) -> Void) {
        stop()
        let next = CameraStream { [weak self] source, frame in
            guard let self, self.stream === source else { return }
            switch frame {
            case .image(let image): onFrame(image)
            case .error(let message):
                self.stop()
                onError(message)
            }
        }
        stream = next

        // A permission dialog may outlive a camera switch or a closed view.
        AVCaptureDevice.requestAccess(for: .video) { [weak self, weak next] allowed in
            DispatchQueue.main.async {
                guard let self, let next, self.stream === next else { return }
                guard allowed else {
                    self.stop()
                    onError("Нет доступа к камере. Разрешите его в настройках iPhone.")
                    return
                }
                let queue = self.queue
                let start = DispatchWorkItem { next.start(front: front, queue: queue) }
                self.pendingStart = start
                queue.async(execute: start)
            }
        }
    }

    func stop() {
        pendingStart?.cancel()
        pendingStart = nil
        guard let old = stream else { return }
        stream = nil
        queue.async { old.stop() }
    }

    deinit {
        pendingStart?.cancel()
        if let stream { queue.async { stream.stop() } }
    }
}

// One delegate per run: even a late buffer from the previous lens keeps its old identity.
private nonisolated final class CameraStream: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Event {
        case image(CGImage)
        case error(String)
    }

    private let deliver: @MainActor (CameraStream, Event) -> Void
    private let frameSlot = DispatchSemaphore(value: 1)
    private var session: AVCaptureSession?
    private lazy var context = CIContext(options: [.cacheIntermediates: false])
    private var lastTime = -Double.infinity

    init(deliver: @escaping @MainActor (CameraStream, Event) -> Void) {
        self.deliver = deliver
    }

    // Configuration, capture callbacks and teardown share one serial queue.
    func start(front: Bool, queue: DispatchQueue) {
        let session = AVCaptureSession()
        session.automaticallyConfiguresApplicationAudioSession = false
        let output = AVCaptureVideoDataOutput()
        let unavailable = "Камера недоступна. Попробуйте открыть её снова."
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video,
                                                   position: front ? .front : .back),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return fail(unavailable) }
        session.addInput(input)
        guard session.canSetSessionPreset(.hd1280x720) else { return fail(unavailable) }
        session.sessionPreset = .hd1280x720
        guard session.canAddOutput(output) else { return fail(unavailable) }
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.addOutput(output)

        guard let connection = output.connection(with: .video) else { return fail(unavailable) }
        // The native sensor mounting varies, notably on Center Stage front cameras.
        let portrait = (connection.videoRotationAngle + 90).truncatingRemainder(dividingBy: 360)
        guard connection.isVideoRotationAngleSupported(portrait),
              connection.isVideoMirroringSupported else { return fail(unavailable) }
        connection.videoRotationAngle = portrait
        connection.automaticallyAdjustsVideoMirroring = false
        // The same pixels feed the preview, OCR and dial reader on both lenses.
        connection.isVideoMirrored = false

        self.session = session
        for name in [AVCaptureSession.wasInterruptedNotification, AVCaptureSession.runtimeErrorNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(interrupted(_:)),
                                                   name: name, object: session)
        }
        session.startRunning()
        if !session.isRunning { fail(unavailable) }
    }

    func stop() {
        NotificationCenter.default.removeObserver(self)
        session?.stopRunning()
        session = nil
    }

    @objc private func interrupted(_ notification: Notification) {
        fail("Работа камеры прервана. Откройте камеру снова.")
    }

    private func fail(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.deliver(self, .error(message))
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        // ~15 fps at 30/60 Hz. Drop before rendering if the UI still has a pending frame.
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard time - lastTime >= 0.060, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              frameSlot.wait(timeout: .now()) == .success else { return }
        lastTime = time
        let input = CIImage(cvPixelBuffer: buffer)
        guard let frame = context.createCGImage(input, from: input.extent) else {
            frameSlot.signal()
            return fail("Не удалось получить изображение с камеры.")
        }
        DispatchQueue.main.async { [weak self, frameSlot] in
            defer { frameSlot.signal() }
            guard let self else { return }
            self.deliver(self, .image(frame))
        }
    }
}
