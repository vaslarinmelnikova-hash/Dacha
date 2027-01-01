import Foundation

enum Dial {
    // Angles run clockwise from twelve; lengths are fractions of the guide radius.
    private struct Hand {
        var angle: Double
        let score: Double
        var length: Double
        var width = 0.0
    }

    private static func wrap(_ angle: Double) -> Double {
        (angle + 360).truncatingRemainder(dividingBy: 360)
    }

    private static func distance(_ a: Double, _ b: Double) -> Double {
        abs(wrap(a - b + 180) - 180)
    }

    private static func ray(_ gray: [UInt8], _ size: Int, _ x: Double, _ y: Double,
                            _ radius: Double, _ angle: Double, _ step: Double) -> Hand {
        let dx = sin(angle * (.pi / 180)), dy = -cos(angle * (.pi / 180))
        let offset = Int(floor(-dy * radius * 0.105 + 0.5)) + size * Int(floor(dx * radius * 0.105 + 0.5))
        var score = 0.0, length = 0.0, r = 0.15
        var misses = 0
        while r < 0.88 {
            // Require continuous contrast against parallel strips on both sides.
            let i = Int((x + dx * r * radius).rounded()) + size * Int((y + dy * r * radius).rounded())
            let left = Int(gray[i]) - Int(gray[i - offset])
            let right = Int(gray[i]) - Int(gray[i + offset])
            let contrast = left * right > 0 ? min(abs(left), abs(right)) : 0
            if contrast > 24 {
                length = r
                misses = 0
                score += min(1, Double(contrast) / 80) * step
            } else {
                misses += 1
                // Don't bridge the gap from a short hand to a printed numeral.
                if Double(misses) * step > (r > 0.45 ? 0.04 : 0.075) { break }
            }
            r += step
        }
        return Hand(angle: wrap(angle), score: score, length: length)
    }

    private static func peaks(_ sample: (Double) -> Hand, step: Double) -> [Hand] {
        let rays = stride(from: 0.0, to: 360, by: step).map(sample).sorted { $0.score > $1.score }
        var best: [Hand] = []
        for ray in rays {
            if ray.score < 0.17 || best.count == 4 { break }
            if best.allSatisfy({ distance($0.angle, ray.angle) > 14 }) { best.append(ray) }
        }
        return best
    }

    private static func refine(_ sample: (Double) -> Hand, peak: Hand) -> Hand {
        var weight = 0.0, sum = 0.0
        var lengths: [Double] = []
        for d in stride(from: -8.0, through: 8, by: 0.5) {
            let ray = sample(peak.angle + d)
            let w = ray.score * ray.score
            if ray.score >= peak.score * 0.5 { lengths.append(ray.length) }
            weight += w
            sum += w * d
        }
        // Center broad shafts and discount isolated rays extended by a second hand.
        lengths.sort(by: >)
        return Hand(angle: wrap(peak.angle + sum / weight), score: peak.score,
                    length: lengths[Int(Double(lengths.count) * 0.3)], width: weight / (peak.score * peak.score))
    }

    private static func interpret(_ hands: [Hand]) -> (hours: Int, minutes: Int)? {
        var best = 0.0, runnerUp = 0.0
        var result: (hours: Int, minutes: Int)?
        for minute in hands where minute.length >= 0.52 && minute.score >= 0.28 {
            let minutes = Int((minute.angle / 6).rounded()) % 60
            let advance = Double(minutes) / 2
            for hour in hands where hour.length >= 0.36 && hour.score >= 0.23 {
                if distance(hour.angle, minute.angle) < 15 || hour.length > minute.length + 0.055 { continue }
                let hours = ((hour.angle - advance) / 30).rounded()
                let error = distance(hour.angle, hours * 30 + advance)
                if error > 9 { continue }
                let score = minute.score + hour.score + (minute.length - hour.length) * 0.7
                    + 0.015 * (min(minute.width, 10) + min(hour.width, 14)) - error * 0.027
                if score > best {
                    runnerUp = best
                    best = score
                    result = (hours == 0 ? 12 : Int(hours), minutes)
                } else {
                    runnerUp = max(runnerUp, score)
                }
            }
        }
        return best >= 0.65 && best - runnerUp >= 0.06 ? result : nil
    }

    static func read(gray: [UInt8], size: Int, radius: Double) -> (hours: Int, minutes: Int)? {
        guard size > 0, size <= gray.count / size, gray.count == size * size,
              radius >= 40, radius <= Double(size) * 0.46 else { return nil }

        // Search coarsely for the hub, then resample only the best candidate.
        var best = 0.0, x = 0.0, y = 0.0
        for u in -3...3 {
            for v in -3...3 {
                let cx = Double(size) / 2 + Double(u) * radius * 0.03
                let cy = Double(size) / 2 + Double(v) * radius * 0.03
                func sample(_ angle: Double) -> Hand { ray(gray, size, cx, cy, radius, angle, 0.04) }
                let pair = peaks(sample, step: 2)
                guard pair.count >= 2 else { continue }
                var score = -hypot(Double(u), Double(v)) * 0.06
                for p in pair.prefix(2) {
                    score += min(0.48, p.score) + 0.15 * min(sample(p.angle - 3).score, sample(p.angle + 3).score)
                }
                if score > best {
                    best = score
                    x = cx
                    y = cy
                }
            }
        }
        guard best > 0 else { return nil }
        func sample(_ angle: Double) -> Hand { ray(gray, size, x, y, radius, angle, 0.015) }
        return interpret(peaks(sample, step: 0.5).map { refine(sample, peak: $0) })
    }
}
