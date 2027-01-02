import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

enum GlassIntent: Equatable {
    case command(Command), sign(translate: Bool), exit, wake, unknown

    // Unlike a tap on the Mobile microphone, ambient speech is not a command.
    static func parse(_ phrase: String, awake: Bool = false) -> GlassIntent? {
        var words = Command.normalized(phrase).split(separator: " ").filter { $0 != "пожалуйста" }
        if let wake = words.lastIndex(where: { $0 == "астра" || $0 == "astra" }) {
            words.removeFirst(wake + 1)
            if words.isEmpty { return .wake }
        } else if !awake || words.isEmpty { return nil }

        let text = words.joined(separator: " ")
        switch text {
        case "выход", "выйди", "закрой очки", "выключи очки", "выйди из режима очков",
             "вернись в приложение", "закрой glass": return .exit
        default: break
        }
        let verbs: Set<Substring> = ["прочитай", "читай", "озвучь", "переведи"]
        if let first = words.first, verbs.contains(first) {
            let targets: Set<Substring> = ["вывеску", "табличку", "надпись", "указатель", "это"]
            let allowed = verbs.union(targets).union(["и", "эту", "этот", "мне", "вслух", "текст", "на", "русский", "английский"])
            guard words.allSatisfy(allowed.contains) else { return .unknown }
            let translate = words.contains("переведи")
            if words.contains(where: targets.contains) { return .sign(translate: translate) }
            return .command(translate ? .translate : .read)
        }
        guard let command = Command.parse(text), command != .camera else { return .unknown }
        return .command(command)
    }
}

enum HandSignal {
    case pose(GesturePose)
    case pointing(FingerRay)

    static func classify(wrist: CGPoint, fingers: [[CGPoint]]) -> HandSignal? {
        guard let flags = GesturePose.extendedFingers(wrist: wrist, fingers: fingers) else { return nil }
        if flags == [true, false, false, false] {
            let index = fingers[0]
            return FingerRay(joint: index[1], tip: index[2]).map(HandSignal.pointing)
        }
        return GesturePose.classify(flags).map(HandSignal.pose)
    }
}

struct TextLine {
    let text: String
    let rect: CGRect
}

/// Landmarks and OCR bounds use the same upright, bottom-left Vision pixel space.
/// Do not calculate angles in normalized coordinates on a non-square sensor.
struct FingerRay {
    let tip: CGPoint
    let dx: CGFloat
    let dy: CGFloat

    init?(joint: CGPoint, tip: CGPoint) {
        let length = hypot(tip.x - joint.x, tip.y - joint.y)
        guard length >= 8 else { return nil }
        self.tip = tip
        dx = (tip.x - joint.x) / length
        dy = (tip.y - joint.y) / length
    }

    func select(_ lines: [TextLine], in size: CGSize) -> String? {
        let scale = min(size.width, size.height)
        guard scale > 0 else { return nil }
        // Test the four corners plus each edge where the ray could enter.
        // The centre of a long sign need not lie on the pointing ray.
        var candidates: [(line: TextLine, score: CGFloat)] = []
        for line in lines where !line.rect.isEmpty {
            let r = line.rect
            var best = CGFloat.infinity
            func consider(_ x: CGFloat, _ y: CGFloat) {
                let along = x * dx + y * dy
                let across = abs(x * dy - y * dx)
                guard along >= 0, along <= scale * 0.8,
                      across <= scale * 0.035 + along * 0.32 else { return }
                best = min(best, along + 2 * across)
            }
            let left = r.minX - tip.x, right = r.maxX - tip.x
            let bottom = r.minY - tip.y, top = r.maxY - tip.y
            if r.contains(tip) { best = 0 }
            for x in [left, right] {
                consider(x, bottom)
                consider(x, top)
                if abs(dx) > 0.001 { consider(x, min(top, max(bottom, x * dy / dx))) }
            }
            if abs(dy) > 0.001 {
                for y in [bottom, top] { consider(min(right, max(left, y * dx / dy)), y) }
            }
            if best.isFinite { candidates.append((line, best)) }
        }
        candidates.sort { $0.score < $1.score }
        guard let best = candidates.first else { return nil }
        // Never silently choose between two equally plausible signs.
        if candidates.count > 1 && candidates[1].score - best.score < scale * 0.025 { return nil }
        return best.line.text
    }
}

/// Require a steady index finger. Keep the original matching image, never apply
/// old coordinates to a new camera frame while speech recognition finishes.
struct PointingBuffer<Frame> {
    private var previous: (ray: FingerRay, time: TimeInterval)?
    private var sample: (ray: FingerRay, frame: Frame, time: TimeInterval)?

    mutating func observe(_ ray: FingerRay?, frame: Frame, scale: CGFloat, at time: TimeInterval) {
        if let sample, time - sample.time > 3 { self.sample = nil }
        guard let ray else { previous = nil; return }
        defer { previous = (ray, time) }
        guard let last = previous, time - last.time < 0.6,
              last.ray.dx * ray.dx + last.ray.dy * ray.dy > 0.94,
              hypot(last.ray.tip.x - ray.tip.x, last.ray.tip.y - ray.tip.y) < scale * 0.07 else {
            sample = nil
            return
        }
        sample = (ray, frame, time)
    }

    func recent(at time: TimeInterval) -> (ray: FingerRay, frame: Frame)? {
        guard let sample, (0...3).contains(time - sample.time) else { return nil }
        return (sample.ray, sample.frame)
    }
}

struct GlassGestures {
    private var gate = GestureGate()
    private var fistStart: TimeInterval?
    private var lastSample = 0.0

    mutating func observe(_ pose: GesturePose?, at time: TimeInterval) -> GlassIntent? {
        if pose != .fist || time - lastSample > 0.6 { fistStart = nil }
        lastSample = time
        if pose == .fist {
            if let start = fistStart, time - start >= 2.5 { return .exit }
            if fistStart == nil { fistStart = time }
        }
        return gate.observe(pose, at: time).map(GlassIntent.command)
    }
}
