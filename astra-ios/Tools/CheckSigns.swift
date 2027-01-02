import CoreGraphics
import CoreText
import Foundation

/// Exercise real Vision OCR and its coordinate system without a camera or mic.
@main
struct CheckSigns {
    static func main() throws {
        let context = CGContext(data: nil, width: 1000, height: 1200, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1000, height: 1200))
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 84, nil)
        for (text, y) in [("Museum", 850), ("Library", 250)] {
            let string = NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)
            ])
            let line = CTLineCreateWithAttributedString(string)
            context.textPosition = CGPoint(x: 350, y: y)
            CTLineDraw(line, context)
        }
        let frame = context.makeImage()!
        let tip = CGPoint(x: 500, y: 600)
        for (joint, expected) in [(CGPoint(x: 500, y: 500), "museum"),
                                  (CGPoint(x: 500, y: 700), "library"),
                                  (CGPoint(x: 400, y: 600), "")] {
            let ray = FingerRay(joint: joint, tip: tip)!
            let result = try TextReader.read(frame, pointing: ray).lowercased()
            print("Glass OCR: \(result.debugDescription), expected \(expected.debugDescription)")
            precondition(result == expected)
        }
    }
}
