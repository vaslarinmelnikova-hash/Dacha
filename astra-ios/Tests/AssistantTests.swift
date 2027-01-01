import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import AstraCore

final class AssistantTests: XCTestCase {
    func testVoiceCommands() {
        XCTAssertEqual(Command.parse("Астра, пожалуйста, найди мой телефон!"), .search("телефон"))
        XCTAssertEqual(Command.parse("Где находится стиральная машина?"), .search("стиральная машина"))
        XCTAssertEqual(Command.parse("Прочитай текст"), .read)
        XCTAssertEqual(Command.parse("Астра, переведи"), .translate)
        XCTAssertEqual(Command.parse("Который час?"), .clock)
        XCTAssertNil(Command.parse("Где мой"))
        XCTAssertNil(Command.parse("Не открывай камеру"))
    }

    func testSearchAndRelativePosition() {
        let cup = Detection(name: "Чашка", score: 0.9, rect: CGRect(x: 0.7, y: 0.1, width: 0.2, height: 0.2))
        XCTAssertTrue(cup.matches(Command.objectKey("кружку")))
        XCTAssertFalse(cup.matches(Command.objectKey("шкаф")))
        XCTAssertEqual(cup.description, "Чашка справа вверху")
    }

    func testGestureClassification() {
        let open = [CGPoint(x: 0, y: 20), CGPoint(x: 0, y: 40), CGPoint(x: 0, y: 70)]
        let closed = [open[0], open[1], open[0]]
        XCTAssertEqual(GesturePose.classify(wrist: .zero, fingers: [open, open, closed, closed]), .victory)
        XCTAssertEqual(GesturePose.classify(wrist: .zero, fingers: Array(repeating: closed, count: 4)), .fist)
        XCTAssertNil(GesturePose.classify(wrist: .zero, fingers: [open, closed]))
    }

    func testHoldReleaseAndDroppedFrames() {
        var gate = GestureGate()
        XCTAssertNil(gate.observe(.palm, at: 1))
        XCTAssertNil(gate.observe(.palm, at: 2))
        XCTAssertNil(gate.observe(.palm, at: 2.5))
        XCTAssertEqual(gate.observe(.palm, at: 3), .describe)
        XCTAssertNil(gate.observe(.palm, at: 3.5))
        XCTAssertNil(gate.observe(nil, at: 3.6))
        XCTAssertNil(gate.observe(nil, at: 4))
        XCTAssertNil(gate.observe(.palm, at: 4.1))
        XCTAssertNil(gate.observe(.palm, at: 4.6))
        XCTAssertEqual(gate.observe(.palm, at: 5.1), .describe)
    }

    func testOnlyPrivateCameraAddresses() {
        for good in ["http://192.168.4.1/capture", "http://10.0.1.9:8080/frame.jpg", "https://172.31.0.1"] {
            XCTAssertNotNil(CameraAddress.url(from: good))
        }
        for bad in ["file:///tmp/a", "https://example.com", "http://127.0.0.1", "http://172.32.0.1",
                    "http://10.0.0.5@other.com", "http://10.0.0.1:0", "http://10.0.0.256", "http://10.0.0.01"] {
            XCTAssertNil(CameraAddress.url(from: bad))
        }
    }
}
