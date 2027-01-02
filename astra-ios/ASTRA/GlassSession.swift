import SwiftUI
import Translation

/// Glass never navigates to Mobile's document reader or freezes the preview.
struct GlassPreview: View {
    @ObservedObject var session: GlassSession
    let image: CGImage?

    var body: some View {
        let request = session.translation
        Color.black
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                }
            }
            .ignoresSafeArea()
            .statusBarHidden()
            .persistentSystemOverlays(.hidden)
            .translationTask(request?.configuration) { translator in
                guard let request, !Task.isCancelled else { return }
                let result = try? await translator.translate(request.text)
                guard !Task.isCancelled else { return }
                session.translated(result?.targetText, for: request)
            }
    }
}

@MainActor
final class GlassSession: ObservableObject {
    struct TranslationRequest {
        let id = UUID()
        let text: String
        let configuration: TranslationSession.Configuration
        let language: String
    }

    @Published private(set) var translation: TranslationRequest?
    private let voice: Voice
    private let analysis: Analysis
    private let allowServer: Bool
    private let exit: (String?) -> Void
    private let previousIdleSetting = UIApplication.shared.isIdleTimerDisabled
    private var active = true
    private var frame: CGImage?
    private var lastAnswer: (text: String, language: String)?
    private var awakeUntil = 0.0
    private var gestures = GlassGestures()
    private var pointer = PointingBuffer<CGImage>()
    private var lastHand = 0.0
    private var handTask: Task<Void, Never>?
    private var action: Task<Void, Never>?
    private var waitingForPoint: Bool?
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    init(voice: Voice, analysis: Analysis, allowServer: Bool, exit: @escaping (String?) -> Void) {
        self.voice = voice
        self.analysis = analysis
        self.allowServer = allowServer
        self.exit = exit
        UIApplication.shared.isIdleTimerDisabled = true
        voice.onSessionFailure = { [weak self] error in self?.exit(error) }
    }

    func stop() {
        active = false
        UIApplication.shared.isIdleTimerDisabled = previousIdleSetting
        voice.onSessionFailure = nil
        handTask?.cancel()
        cancelAction()
        frame = nil
    }

    private func cancelAction() {
        voice.stop()
        action?.cancel()
        action = nil
        waitingForPoint = nil
        translation = nil
        pointer = PointingBuffer()
    }

    func receive(_ image: CGImage) {
        guard active else { return }
        let first = frame == nil
        frame = image
        if first { listen() }
        let time = now
        guard handTask == nil, time - lastHand > 0.11 else { return }
        lastHand = time
        handTask = Task {
            let signal = await analysis.hand(in: image)
            guard !Task.isCancelled else { return }
            handTask = nil
            guard now - time < 0.6 else { return }
            var pose: GesturePose?
            var ray: FingerRay?
            switch signal {
            case .pointing(let direction): ray = direction
            case .pose(let gesture): pose = gesture
            case nil: break
            }
            pointer.observe(ray, frame: image, scale: CGFloat(min(image.width, image.height)), at: time)
            if let intent = gestures.observe(pose, at: time) {
                perform(intent)
            } else if let waitingForPoint, pointer.recent(at: now) != nil {
                perform(.sign(translate: waitingForPoint))
            }
        }
    }

    // Recognition is suspended while speaking, so ASTRA cannot trigger itself.
    private func listen() {
        guard active else { return }
        voice.listen(mode: .glass(allowServer: allowServer)) { [weak self] text in
            guard let self, self.active else { return }
            if let intent = GlassIntent.parse(text, awake: self.now < self.awakeUntil) {
                self.perform(intent)
            } else {
                self.action = Task {
                    do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                    self.listen()
                }
            }
        }
    }

    private func perform(_ intent: GlassIntent) {
        guard active, let frame else { return }
        let point = pointer.recent(at: now)
        if intent != .wake { cancelAction() }
        awakeUntil = 0
        switch intent {
        case .exit: exit(nil)
        case .wake:
            awakeUntil = now + 7
            listen()
        case .unknown: say("Не поняла команду. Скажите: Астра, прочитай вывеску.")
        case .sign(let translate):
            if let point {
                read(point.frame, pointing: point.ray, translate: translate)
            } else {
                // The hand may enter the picture after the spoken command.
                waitingForPoint = translate
                action = Task {
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                    waitingForPoint = nil
                    say("Не вижу, куда вы показываете. Повторите команду и укажите пальцем на надпись.")
                }
            }
        case .command(.stop): listen()
        case .command(.repeatAnswer):
            if let lastAnswer { say(lastAnswer.text, language: lastAnswer.language) }
            else { say("Пока нечего повторять.") }
        case .command(.read), .command(.translate):
            read(point?.frame ?? frame, pointing: point?.ray, translate: intent == .command(.translate))
        case .command(.clock):
            action = Task {
                let time = await analysis.clock(in: frame)
                guard !Task.isCancelled else { return }
                say(time ?? "Не вижу стрелки. Поместите часы в центр кадра.")
            }
        case .command(.search(let name)): describe(frame, room: true, target: name)
        case .command(.room): describe(frame, room: true)
        case .command(.describe): describe(frame, room: false)
        case .command(.camera): listen()
        }
    }

    private func describe(_ frame: CGImage, room: Bool, target: String? = nil) {
        action = Task {
            let objects = try? await analysis.objects(in: frame, room: room)
            guard !Task.isCancelled else { return }
            guard let objects else { say("Не удалось распознать предметы."); return }
            if let target {
                let key = Command.objectKey(target)
                say(objects.first { $0.matches(key) }?.description ?? "Не вижу: \(target)")
            } else {
                say(Detection.summary(objects))
            }
        }
    }

    private func read(_ image: CGImage, pointing: FingerRay?, translate: Bool) {
        action = Task {
            let text = try? await analysis.text(in: image, pointing: pointing)
            guard !Task.isCancelled else { return }
            guard let text, !text.isEmpty else {
                say(pointing == nil ? "Не вижу текста." : "Не могу выбрать надпись. Покажите точнее и повторите команду.")
                return
            }
            let russian = isRussian(text)
            guard translate else { say(text, language: russian ? "ru-RU" : "en-US"); return }
            let source = Locale.Language(identifier: russian ? "ru" : "en")
            let target = Locale.Language(identifier: russian ? "en" : "ru")
            // Never bring up a language download prompt over the feed.
            let status = await LanguageAvailability().status(from: source, to: target)
            guard !Task.isCancelled else { return }
            guard status == .installed else {
                say("Для перевода сначала загрузите русский и английский языки в режиме Текст.")
                return
            }
            translation = TranslationRequest(text: text, configuration: .init(source: source, target: target),
                                             language: russian ? "en-US" : "ru-RU")
        }
    }

    func translated(_ text: String?, for request: TranslationRequest) {
        guard active, translation?.id == request.id else { return }
        translation = nil
        if let text, !text.isEmpty { say(text, language: request.language) }
        else { say("Не удалось перевести надпись.") }
    }

    private func say(_ text: String, language: String = "ru-RU") {
        guard active else { return }
        lastAnswer = (text, language)
        voice.speak(text, language: language) { [weak self] in self?.listen() }
    }
}
