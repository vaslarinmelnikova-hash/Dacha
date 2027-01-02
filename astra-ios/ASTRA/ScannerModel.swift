import SwiftUI
import PhotosUI

enum ScanMode: String, CaseIterable {
    case vision = "Зрение", text = "Текст", clock = "Часы"

    var icon: String {
        switch self {
        case .vision: return "viewfinder"
        case .text: return "text.viewfinder"
        case .clock: return "clock"
        }
    }
}

enum Input: Equatable {
    case demo(Sample), photo, phone(front: Bool), glasses, frozen

    var live: Bool {
        switch self {
        case .phone, .glasses: return true
        default: return false
        }
    }

    var title: String {
        switch self {
        case .demo: return "Демо"
        case .photo: return "Фото"
        case .phone(let front): return front ? "Селфи" : "Камера"
        case .glasses: return "Glass"
        case .frozen: return "Стоп-кадр"
        }
    }
}

struct Document: Identifiable {
    let id = UUID()
    let text: String
    let translate: Bool
    let autoplay: Bool
}

@MainActor
final class ScannerModel: ObservableObject {
    @Published private(set) var mode: ScanMode = .vision
    @Published private(set) var source: Input = .demo(.desk)
    @Published private(set) var image: CGImage?
    @Published private(set) var detections: [Detection] = []
    @Published private(set) var query = ""
    @Published private(set) var message = ""
    @Published private(set) var working = false
    @Published private(set) var pose: GesturePose?
    @Published private(set) var glass: GlassSession?
    @Published var document: Document?
    @Published var gestures = false {
        didSet { pose = nil; gate = GestureGate() }
    }
    var awaitingCommand = false
    let voice = Voice()
    private let camera = Camera()
    private let glasses = Glasses()
    private let analysis = Analysis()
    private var gate = GestureGate()
    private var lastAnswer = ""
    private var lastDetection = 0.0
    private var lastGesture = 0.0
    private var announced = false
    private var work: Task<Void, Never>?
    private var generation = 0
    private var previousStream: Input?
    private var address = ""

    var visible: [Detection] {
        let key = Command.objectKey(query)
        return detections.filter { $0.matches(key) }
    }

    var status: String {
        if !message.isEmpty { return message }
        if image == nil { return source.live ? "Подключаю камеру…" : "Выберите фото или камеру" }
        switch mode {
        case .text: return "Заполните кадр печатным текстом"
        case .clock: return "Совместите циферблат с кругом"
        case .vision:
            if !query.isEmpty {
                return visible.first?.description ?? (source.live ? "Ищу: \(query)" : "Не вижу: \(query)")
            }
            if let first = detections.first { return first.description }
            return source.live ? "Ищу предметы…" : "Попробуйте анализ комнаты"
        }
    }

    func sample(_ sample: Sample) {
        reset(.demo(sample))
        mode = sample == .dial ? .clock : sample == .sign ? .text : .vision
        image = sample.image()
        if mode == .vision { detect(room: sample == .room) }
    }

    func photo(_ item: PhotosPickerItem) {
        reset(.photo)
        let token = generation
        working = true
        message = "Открываю снимок…"
        work = Task {
            let data = try? await item.loadTransferable(type: Data.self)
            guard !Task.isCancelled, token == generation else { return }
            if let data {
                let frame = await analysis.photo(data)
                guard !Task.isCancelled, token == generation else { return }
                image = frame
            }
            work = nil
            working = false
            message = image == nil ? "Не удалось открыть снимок" : ""
            if mode == .vision { detect(room: false) }
        }
    }

    func stream(_ input: Input, url: String? = nil, handsFree: Bool = false, allowServer: Bool = false) {
        guard input.live else { return }
        reset(input)
        if handsFree {
            mode = .vision
            glass = GlassSession(voice: voice, analysis: analysis, allowServer: allowServer) { [weak self] error in
                self?.leaveGlass(error)
            }
        }
        if let url { address = url }
        let token = generation
        let receive: (CGImage) -> Void = { [weak self] frame in
            guard let self, self.generation == token else { return }
            self.image = frame
            if let glass = self.glass { glass.receive(frame) }
            else { self.analyzeLiveFrame() }
        }
        let failed: (String) -> Void = { [weak self] error in
            guard let self, self.generation == token else { return }
            if self.glass != nil { self.leaveGlass(error) }
            else {
                self.reset(.frozen)
                self.message = error
            }
        }
        if case .phone(let front) = input {
            camera.start(front: front, onFrame: receive, onError: failed)
        } else {
            glasses.start(address: address, onFrame: receive, onError: failed)
        }
    }

    private func leaveGlass(_ error: String? = nil) {
        reset(.demo(.desk))
        image = Sample.desk.image()
        message = error ?? "Режим Glass выключен"
    }

    func toggleCamera() {
        if source.live {
            freeze()
            if mode == .vision { detect(room: false) }
        }
        else { stream(previousStream ?? .phone(front: false)) }
    }

    private func freeze() {
        guard source.live else { return }
        let snapshot = image
        let live = source
        reset(.frozen)
        previousStream = live
        image = snapshot
    }

    func select(_ newMode: ScanMode) {
        guard newMode != mode else { return }
        if case .demo = source {
            sample(newMode == .clock ? .dial : newMode == .text ? .sign : .desk)
            return
        }
        cancelWork()
        mode = newMode
        clearSearch()
        detections = []
        if mode == .vision && !source.live { detect(room: false) }
    }

    func reset(_ input: Input) {
        generation += 1
        glass?.stop()
        glass = nil
        camera.stop()
        glasses.stop()
        cancelWork()
        source = input
        previousStream = nil
        image = nil
        detections = []
        pose = nil
        gate = GestureGate()
        lastAnswer = ""
        clearSearch()
    }

    private func cancelWork() {
        work?.cancel()
        work = nil
        working = false
        voice.stop()
    }

    func suspend() {
        if glass != nil { leaveGlass(); return }
        voice.stop()
        if source.live { freeze() }
        else if working { cancelWork(); message = "Обработка остановлена" }
    }

    func clearSearch() {
        query = ""
        message = ""
        announced = false
    }

    func run(_ command: Command, spoken: Bool = false) {
        voice.stop()
        switch command {
        case .camera: stream(.phone(front: false))
        case .stop: cancelWork(); clearSearch()
        case .repeatAnswer: answer(lastAnswer.isEmpty ? "Пока нечего повторять" : lastAnswer)
        case .search(let term):
            if mode != .vision { select(.vision) }
            guard image != nil else { message = "Сначала откройте снимок или камеру"; return }
            clearSearch()
            query = term
            if visible.isEmpty && (!source.live || ["дверь", "шкаф", "окно"].contains(Command.objectKey(term))) {
                let saved = query
                freeze()
                query = saved
                detect(room: true)
            } else { reportMatch() }
        case .describe, .room:
            if mode != .vision { select(.vision) }
            clearSearch()
            if command == .room { freeze() }
            detect(room: command == .room, describe: true)
        case .read, .translate, .clock:
            guard let frame = image else { message = "Сначала откройте снимок или камеру"; return }
            freeze()
            cancelWork()
            clearSearch()
            mode = command == .clock ? .clock : .text
            working = true
            message = command == .clock ? "Ищу стрелки…" : "Распознаю текст…"
            work = Task {
                if command == .clock {
                    let time = await analysis.clock(in: frame)
                    guard !Task.isCancelled else { return }
                    answer(time ?? "Не вижу стрелки. Совместите часы с кругом.")
                } else {
                    let result = try? await analysis.text(in: frame)
                    guard !Task.isCancelled else { return }
                    message = ""
                    document = Document(text: result ?? "", translate: command == .translate, autoplay: spoken)
                }
                working = false
                work = nil
            }
        }
    }

    func submit(_ phrase: String, spoken: Bool) {
        if let command = Command.parse(phrase) { run(command, spoken: spoken) }
        else if !spoken { run(.search(phrase)) }
        else { answer("Не поняла. Скажите «Прочитай текст» или «Найди телефон».") }
    }

    private func answer(_ text: String) {
        message = text
        lastAnswer = text
        voice.speak(text)
    }

    private func reportMatch() {
        guard !query.isEmpty, !announced else { return }
        if let match = visible.first {
            lastAnswer = match.description
        } else if !source.live {
            lastAnswer = "Не вижу: \(query)"
        } else { return }
        voice.speak(lastAnswer)
        announced = true
    }

    private func detect(room: Bool, describe: Bool = false) {
        guard let frame = image else { return }
        cancelWork()
        working = true
        message = room ? "Изучаю комнату…" : "Анализирую кадр…"
        work = Task {
            let result = try? await analysis.objects(in: frame, room: room)
            guard !Task.isCancelled else { return }
            detections = result ?? []
            work = nil
            working = false
            message = ""
            guard result != nil else { message = "Модель зрения недоступна"; return }
            if describe {
                answer(Detection.summary(detections))
            } else { reportMatch() }
        }
    }

    // Drop excess frames rather than queueing work behind the camera preview.
    private func analyzeLiveFrame() {
        guard work == nil, let frame = image, !awaitingCommand, !voice.listening else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let hands = gestures && now - lastGesture > 0.11
        let objects = mode == .vision && now - lastDetection > 0.35
        guard hands || objects else { return }
        work = Task {
            if hands {
                lastGesture = now
                let hand = await analysis.gesture(in: frame)
                guard !Task.isCancelled else { return }
                pose = gestures ? hand : nil
                if gestures, let command = gate.observe(hand, at: now), !awaitingCommand, !voice.listening {
                    work = nil
                    run(command, spoken: true)
                    return
                }
            }
            if objects {
                lastDetection = now
                let result = try? await analysis.objects(in: frame, room: false)
                guard !Task.isCancelled else { return }
                detections = result ?? []
                if result == nil { message = "Модель зрения недоступна" }
                if !awaitingCommand && !voice.listening { reportMatch() }
            }
            work = nil
        }
    }
}
