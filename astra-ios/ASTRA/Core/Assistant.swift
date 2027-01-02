import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

func isRussian(_ text: String) -> Bool {
    text.filter { ("а"..."я").contains($0.lowercased()) || $0.lowercased() == "ё" }.count * 2
        > text.filter(\.isLetter).count
}

enum Command: Equatable {
    case describe, room, read, translate, clock, stop, camera, repeatAnswer
    case search(String)

    static func parse(_ phrase: String) -> Command? {
        var words = normalized(phrase).split(separator: " ").filter { $0 != "пожалуйста" }
        if words.first == "астра" || words.first == "astra" { words.removeFirst() }
        switch words.joined(separator: " ") {
        case "что ты видишь", "что видишь", "что в кадре", "что передо мной", "опиши кадр": return .describe
        case "комната", "анализ комнаты", "опиши комнату", "что в комнате": return .room
        case "читай", "прочитай", "прочитай текст", "прочитай вслух", "что здесь написано", "озвучь": return .read
        case "перевод", "переведи", "переведи текст", "переведи на русский", "переведи на английский": return .translate
        case "сколько времени", "который час", "считай время", "часы": return .clock
        case "открой камеру", "включи камеру", "камера": return .camera
        case "стоп", "отмена", "замолчи", "остановись": return .stop
        case "повтори", "повтори ответ": return .repeatAnswer
        default:
            guard let first = words.first, ["найди", "ищи", "покажи", "где", "найти"].contains(first) else { return nil }
            let object = words.dropFirst().drop { ["мой", "мою", "мои", "мне", "находится"].contains($0) }
            return object.isEmpty ? nil : .search(object.joined(separator: " "))
        }
    }

    static func normalized(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "ё", with: "е")
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    static func objectKey(_ name: String) -> String {
        let word = normalized(name)
        switch word {
        case "айфон", "мобильник", "смартфон", "мобильный телефон": return "телефон"
        case "стул", "стулья": return "стул"
        case "телевизор", "тв", "монитор": return "экран"
        case "кружка", "кружку", "стакан", "чашку": return "чашка"
        case "шкафа", "шкафы": return "шкаф"
        case "кот", "кота", "кошку": return "кошка"
        case "лампа", "лампу", "торшер": return "светильник"
        case "двери": return "дверь"
        case "мышка", "мышку": return "мышь"
        case "цветок", "цветы": return "растение"
        default:
            if word.hasSuffix("ку") { return String(word.dropLast()) + "а" }
            return word
        }
    }
}

struct Detection {
    let name: String
    let score: Double
    let rect: CGRect  // Normalized, top-left origin in an upright frame.

    var description: String {
        let side = rect.midX < 0.36 ? "слева" : rect.midX > 0.64 ? "справа" : "по центру"
        let height = rect.midY < 0.33 ? " вверху" : rect.midY > 0.67 ? " внизу" : ""
        return "\(score < 0.5 ? "Возможно, " : "")\(name) \(side)\(height)"
    }

    func matches(_ key: String) -> Bool {
        key.isEmpty || Command.objectKey(name) == key
    }

    static func summary(_ objects: [Detection]) -> String {
        var names = Set<String>()
        let text = objects.filter { names.insert($0.name).inserted }
            .prefix(5).map(\.description).joined(separator: ". ")
        return text.isEmpty ? "Не вижу знакомых предметов" : text
    }
}

enum GesturePose: String {
    case palm = "Описание"
    case victory = "Читать"
    case fist = "Стоп"

    var command: Command {
        switch self {
        case .palm: return .describe
        case .victory: return .read
        case .fist: return .stop
        }
    }

    // Each finger contains MCP, PIP and tip, measured in image pixels.
    static func extendedFingers(wrist: CGPoint, fingers: [[CGPoint]]) -> [Bool]? {
        guard fingers.count == 4 else { return nil }
        func distance(_ p: CGPoint, _ q: CGPoint) -> CGFloat { hypot(p.x - q.x, p.y - q.y) }
        var flags = [Bool]()
        for points in fingers {
            guard points.count == 3 else { return nil }
            let base = points[0], joint = points[1], tip = points[2]
            let scale = distance(base, joint)
            guard scale > 1 else { return nil }
            let reach = (distance(wrist, tip) - distance(wrist, joint)) / scale
            if reach > 0.55 { flags.append(true) }
            else if reach < 0.12 { flags.append(false) }
            else { return nil }
        }
        return flags
    }

    static func classify(wrist: CGPoint, fingers: [[CGPoint]]) -> GesturePose? {
        guard let flags = extendedFingers(wrist: wrist, fingers: fingers) else { return nil }
        return classify(flags)
    }

    static func classify(_ flags: [Bool]) -> GesturePose? {
        switch flags {
        case [true, true, true, true]: return .palm
        case [true, true, false, false]: return .victory
        case [false, false, false, false]: return .fist
        default: return nil
        }
    }
}

struct GestureGate {
    private var candidate: GesturePose?
    private var started = 0.0
    private var fired: GesturePose?
    private var lastSample = 0.0

    mutating func observe(_ pose: GesturePose?, at time: TimeInterval) -> Command? {
        // A stalled camera cannot count as a sustained gesture.
        if time - lastSample > 0.6 { started = time }
        lastSample = time
        if candidate != pose {
            candidate = pose
            started = time
        }
        if pose == nil && time - started >= 0.25 { fired = nil }
        guard let pose, pose != fired, time - started >= 0.85 else { return nil }
        fired = pose
        return pose.command
    }
}
