import Foundation
import XCTest
@testable import AstraCore

final class DialTests: XCTestCase {
    private let size = 320

    // Rasterize a face independently, including minute ticks and uneven light.
    private func frame(_ h: Int, _ m: Int, dark: Bool = false, offset: Int = 0,
                       second: Int? = nil) -> [UInt8] {
        var hands: [(Double, Double, Double)] = [
            (Double(30 * h) + Double(m) / 2, 70, 5), (Double(6 * m), 98, 3)
        ]
        if let second = second { hands.append((Double(6 * second), 110, 1)) }
        let shafts = hands.map { angle, length, width in
            (sin(angle * .pi / 180), cos(angle * .pi / 180), length, width)
        }
        return (0..<(size * size)).map { i in
            let x = Double(i % size - 160 - offset)
            let y = Double(160 - i / size + offset)
            let r = hypot(x, y)
            let tick = r > 107 && r < 120 && cos(60 * atan2(y, x)) > 0.8
            let ink = tick || r < 9 || shafts.contains { dx, dy, length, width in
                let along = x * dx + y * dy
                return along >= 0 && along < length && abs(x * dy - y * dx) <= width
            }
            return UInt8(((ink != dark ? 35.0 : 222.0) + x / 6).rounded(.toNearestOrEven))
        }
    }

    private func check(_ gray: [UInt8], _ h: Int, _ m: Int, file: StaticString = #file, line: UInt = #line) {
        let time = Dial.read(gray: gray, size: size, radius: 120)
        XCTAssertEqual(time?.hours, h, "\(h):\(m)", file: file, line: line)
        XCTAssertEqual(time?.minutes, m, "\(h):\(m)", file: file, line: line)
    }

    func testReadsClockFaces() {
        for (h, m) in [(1, 45), (12, 25), (3, 0), (6, 0), (8, 53), (11, 52)] {
            check(frame(h, m), h, m)
        }
        check(frame(10, 10, dark: true), 10, 10)
        check(frame(7, 17, offset: 7), 7, 17)
        check(frame(4, 48, second: 25), 4, 48)
    }

    func testRejectsBlankFacesAndCoincidentHands() {
        let blank = [UInt8](repeating: 120, count: size * size)
        for face in [blank, frame(12, 0), frame(11, 59)] {
            XCTAssertNil(Dial.read(gray: face, size: size, radius: 120))
        }
    }

    func testIgnoresPrintedMarkBeyondShortHand() {
        var face = frame(3, 0)
        for y in 156...164 {
            for x in 236...260 { face[y * size + x] = 20 }
        }
        check(face, 3, 0)
    }

    func testRejectsInvalidDimensionsAndRadius() {
        let face = frame(3, 0)
        XCTAssertNil(Dial.read(gray: face, size: size + 1, radius: 120))
        XCTAssertNil(Dial.read(gray: face, size: 0, radius: 120))
        XCTAssertNil(Dial.read(gray: face, size: size, radius: 39))
        XCTAssertNil(Dial.read(gray: face, size: size, radius: 148))
    }
}
