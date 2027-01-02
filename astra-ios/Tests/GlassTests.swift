import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import AstraCore

final class GlassTests: XCTestCase {
    let size = CGSize(width: 720, height: 1280)
    let up = FingerRay(joint: CGPoint(x: 360, y: 180), tip: CGPoint(x: 360, y: 300))!

    func testVoiceAndGestureIntent() {
        XCTAssertEqual(GlassIntent.parse("ASTRA переведи прочитай вывеску"), .sign(translate: true))
        XCTAssertEqual(GlassIntent.parse("Астра, переведи и прочитай эту вывеску!"), .sign(translate: true))
        XCTAssertEqual(GlassIntent.parse("Астра, прочитай надпись"), .sign(translate: false))
        XCTAssertEqual(GlassIntent.parse("Астра, прочитай и переведи текст"), .command(.translate))
        XCTAssertEqual(GlassIntent.parse("Астра найди мой телефон"), .command(.search("телефон")))
        XCTAssertEqual(GlassIntent.parse("Астра, выход"), .exit)
        XCTAssertEqual(GlassIntent.parse("Астра"), .wake)
        XCTAssertEqual(GlassIntent.parse("Прочитай вывеску", awake: true), .sign(translate: false))
        XCTAssertNil(GlassIntent.parse("Прочитай вывеску"))
        XCTAssertNil(GlassIntent.parse("Астрахань, прочитай текст"))
        XCTAssertEqual(GlassIntent.parse("Астра, не переводи вывеску"), .unknown)
    }

    func testPointingRequiresSingleExtendedIndex() {
        let open = [CGPoint(x: 0, y: 20), CGPoint(x: 0, y: 40), CGPoint(x: 0, y: 80)]
        let closed = [open[0], open[1], open[0]]
        let signal = HandSignal.classify(wrist: .zero, fingers: [open, closed, closed, closed])
        guard case .pointing(let ray) = signal else { return XCTFail("Expected an index ray") }
        XCTAssertEqual(ray.dy, 1)
        XCTAssertNil(FingerRay(joint: .zero, tip: .zero))
        XCTAssertNil(HandSignal.classify(wrist: .zero, fingers: [open, [], closed, closed]))
        XCTAssertNil(GesturePose.classify(wrist: .zero, fingers: [open, closed, closed, closed]))
    }

    func testDirectionAndAmbiguity() {
        let sign = TextLine(text: "EXIT", rect: CGRect(x: 320, y: 500, width: 130, height: 60))
        let behind = TextLine(text: "OPEN", rect: CGRect(x: 300, y: 170, width: 120, height: 40))
        let side = TextLine(text: "SHOP", rect: CGRect(x: 100, y: 360, width: 110, height: 48))
        XCTAssertEqual(up.select([side, behind, sign], in: size), "EXIT")
        XCTAssertNil(up.select([side, behind], in: size))
        let left = TextLine(text: "LEFT", rect: CGRect(x: 180, y: 510, width: 170, height: 40))
        let right = TextLine(text: "RIGHT", rect: CGRect(x: 370, y: 510, width: 160, height: 40))
        XCTAssertNil(up.select([left, right], in: size))
        let diagonal = FingerRay(joint: .zero, tip: CGPoint(x: 200, y: 200))!
        let long = TextLine(text: "Museum", rect: CGRect(x: 20, y: 520, width: 550, height: 60))
        XCTAssertEqual(diagonal.select([long], in: size), "Museum")
    }

    func testPointingKeepsTheExactFrameAndExpires() {
        var buffer = PointingBuffer<Int>()
        buffer.observe(up, frame: 1, scale: 720, at: 1)
        XCTAssertNil(buffer.recent(at: 1))
        buffer.observe(up, frame: 2, scale: 720, at: 1.2)
        buffer.observe(nil, frame: 3, scale: 720, at: 1.5)
        XCTAssertEqual(buffer.recent(at: 3)?.frame, 2)
        XCTAssertNil(buffer.recent(at: 4.3))
        buffer.observe(up, frame: 4, scale: 720, at: 5)
        buffer.observe(up, frame: 5, scale: 720, at: 6)
        XCTAssertNil(buffer.recent(at: 6))
    }

    func testFistStopsBeforeExitingAndDroppedFramesResetHold() {
        var gestures = GlassGestures()
        let commands = (0...10).compactMap { gestures.observe(.fist, at: Double($0) / 4) }
        XCTAssertEqual(commands, [.command(.stop), .exit])
        XCTAssertNil(gestures.observe(.fist, at: 6))
        XCTAssertNil(gestures.observe(nil, at: 6.1))
    }
}
