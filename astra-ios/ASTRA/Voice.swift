import AVFoundation
import Combine
import Speech
import UIKit

@MainActor
final class Voice: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    enum ListeningMode: Equatable {
        case single
        case glass(allowServer: Bool)
    }

    @Published private(set) var listening = false
    @Published private(set) var speaking = false
    @Published private(set) var error: String?

    private let session = AVAudioSession.sharedInstance()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ru-RU"))
    private let synthesizer = AVSpeechSynthesizer()
    private var utterance: AVSpeechUtterance?
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var deadline: Task<Void, Never>?
    private var pause: Task<Void, Never>?
    private var onCommand: ((String) -> Void)?
    private var onSpoken: (() -> Void)?
    private var mode = ListeningMode.single
    var onSessionFailure: ((String) -> Void)?
    private var phrase = ""
    private var generation = 0
    private var active = false
    private var interruptions: AnyCancellable?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func listen(mode: ListeningMode = .single, onCommand: @escaping (String) -> Void) {
        stop()
        self.mode = mode
        self.onCommand = onCommand
        listening = true
        observeInterruptions()
        let id = generation
        // Neither system prompt can be dismissed programmatically. Recheck the
        // operation before showing the next prompt and before opening the mic.
        Task { [weak self] in
            guard self?.generation == id else { return }
            let microphone = await AVAudioApplication.requestRecordPermission()
            guard self?.generation == id else { return }
            guard microphone else {
                self?.fail("Разрешите ASTRA доступ к микрофону в настройках iPhone.")
                return
            }
            let status: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            guard let self, self.generation == id else { return }
            switch status {
            case .authorized:
                self.startRecognition(id: id)
            case .restricted:
                self.fail("Распознавание речи ограничено на этом iPhone.")
            default:
                self.fail("Разрешите ASTRA распознавание речи в настройках iPhone.")
            }
        }
    }

    private func startRecognition(id: Int) {
        guard let recognizer, recognizer.isAvailable else {
            fail("Распознавание русской речи недоступно. Проверьте подключение к интернету.")
            return
        }
        if mode == .glass(allowServer: false) && !recognizer.supportsOnDeviceRecognition {
            fail("Русская речь недоступна локально. В настройках Glass можно разрешить распознавание Apple по сети.")
            return
        }
        do {
            // Allow the system-selected Bluetooth headset's hands-free input.
            try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetooth])
            try session.setActive(true)
            active = true
            let engine = AVAudioEngine()
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.channelCount > 0, format.sampleRate > 0 else {
                fail("Микрофон недоступен. Проверьте подключение гарнитуры.")
                return
            }
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.taskHint = mode == .single ? .confirmation : .dictation
            request.contextualStrings = ["Астра", "прочитай вывеску", "переведи вывеску"]
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = mode == .glass(allowServer: false) || recognizer.supportsOnDeviceRecognition
            self.request = request
            Self.installTap(on: input, request: request)
            self.engine = engine
            recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString ?? ""
                let final = result?.isFinal == true
                let failure = error as NSError?
                Task { @MainActor [weak self] in
                    guard let self, self.generation == id else { return }
                    if let failure, !final {
                        // Speech can end a silent request before our own timer.
                        if self.mode != .single && failure.domain == "kAFAssistantErrorDomain" && failure.code == 1110 {
                            self.finishCommand()
                            return
                        }
                        self.fail("Не удалось распознать речь. Попробуйте ещё раз.")
                        return
                    }
                    self.receive(text, final: final)
                }
            }
            engine.prepare()
            try engine.start()
            deadline = finishAfter(.seconds(mode == .single ? 12 : 45))
        } catch {
            fail("Не удалось включить микрофон. Проверьте, не занят ли он другим приложением.")
        }
    }

    // The audio render thread must never enter the main actor or access UI state.
    private nonisolated static func installTap(
        on input: AVAudioInputNode, request: SFSpeechAudioBufferRecognitionRequest
    ) {
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            request.append(buffer)
        }
    }

    private func receive(_ text: String, final: Bool) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, text != phrase {
            phrase = text
            pause?.cancel()
            pause = finishAfter(.milliseconds(mode == .single ? 1500 : 1050))
        }
        if final { finishCommand() }
    }

    private func finishAfter(_ delay: Duration) -> Task<Void, Never> {
        Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard !Task.isCancelled else { return }
            self?.finishCommand()
        }
    }

    private func finishCommand() {
        guard !phrase.isEmpty || mode != .single else {
            fail("Не расслышала. Повторите команду.")
            return
        }
        let text = phrase
        let handler = onCommand
        stop()
        handler?(text)
    }

    func speak(_ text: String, language: String = "ru-RU", onFinish: (() -> Void)? = nil) {
        stop()
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard let voice = AVSpeechSynthesisVoice(language: language) else {
            fail("Голос для этого языка недоступен. Проверьте настройки озвучивания iPhone.")
            return
        }
        do {
            // Playback follows the selected output, including stereo AirPods.
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
            active = true
            observeInterruptions()
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = voice
            self.utterance = utterance
            onSpoken = onFinish
            speaking = true
            synthesizer.speak(utterance)
        } catch {
            fail("Не удалось включить озвучивание. Проверьте аудиовыход iPhone.")
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
    ) {
        playbackEnded(utterance)
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance
    ) {
        playbackEnded(utterance)
    }

    private nonisolated func playbackEnded(_ utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.utterance === utterance else { return }
            let handler = self.onSpoken
            self.stop()
            handler?()
        }
    }

    private func observeInterruptions() {
        let center = NotificationCenter.default
        let interrupted = center.publisher(for: AVAudioSession.interruptionNotification)
            .filter {
                $0.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                    == AVAudioSession.InterruptionType.began.rawValue
            }
        let disconnected = center.publisher(for: AVAudioSession.routeChangeNotification)
            .filter {
                $0.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                    == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            }
        interruptions = interrupted
            .merge(with: disconnected, center.publisher(for: UIApplication.didEnterBackgroundNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.stop()
                self.onSessionFailure?("Звук прерван. Запустите Glass снова.")
            }
    }

    private func fail(_ message: String) {
        stop()
        error = message
        onSessionFailure?(message)
    }

    func stop() {
        generation &+= 1
        interruptions = nil
        onCommand = nil
        onSpoken = nil
        deadline?.cancel()
        deadline = nil
        pause?.cancel()
        pause = nil
        phrase = ""
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        request?.endAudio()
        request = nil
        recognition?.cancel()
        recognition = nil
        if utterance != nil {
            utterance = nil
            synthesizer.stopSpeaking(at: .immediate)
        }
        if active {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            active = false
        }
        listening = false
        speaking = false
        error = nil
    }
}
