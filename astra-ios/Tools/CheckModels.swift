// macOS smoke test for the actual compiled models. See Models/README.md.
import CoreGraphics
import Foundation
import ImageIO

@main
struct CheckModels {
    static func main() throws {
        let detector = ObjectDetector()
        let frame = CGRect(x: 0, y: 0, width: 1, height: 1).insetBy(dx: -1e-9, dy: -1e-9)

        func check(_ sample: String, room: Bool, expected: Set<String>) throws {
            let url = URL(fileURLWithPath: "../astra-clock/\(sample).jpg")
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { throw CocoaError(.fileReadCorruptFile) }

            let results = try detector.detect(image, room: room)
            let names = Set(results.map(\.name))
            print(sample, room, names.sorted())
            precondition(expected.isSubset(of: names), "Missing \(expected.subtracting(names))")
            precondition(room || !names.contains("Дверь"))
            for result in results {
                precondition((0...1).contains(result.score))
                precondition(!result.rect.isEmpty && frame.contains(result.rect))
            }
        }

        try check("workspace", room: false, expected: ["Ноутбук", "Мышь"])
        try check("living-room", room: false, expected: ["Ковёр"])
        try check("living-room", room: true, expected: ["Ковёр", "Диван", "Дверь"])
    }
}
