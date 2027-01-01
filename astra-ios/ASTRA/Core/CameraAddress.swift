import Foundation

enum CameraAddress {
    /// Only literal RFC 1918 addresses. Check the raw authority before URL parsing
    /// can normalize an escaped host, shorthand IPv4, or an octal address.
    static func url(from address: String) -> URL? {
        guard address.utf8.count <= 2048,
              address.utf8.allSatisfy({ (33...126).contains($0) }),
              !address.contains("\\"), !address.contains("#"),
              let separator = address.range(of: "://"),
              ["http", "https"].contains(address[..<separator.lowerBound].lowercased())
        else { return nil }

        let authority = address[separator.upperBound...].prefix { $0 != "/" && $0 != "?" }
        let parts = authority.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2 else { return nil }
        if parts.count == 2 {
            guard let port = UInt16(parts[1]), port > 0, String(port) == parts[1] else { return nil }
        }

        let octets = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4, octets.allSatisfy({ part in
            guard let byte = UInt8(part) else { return false }
            return String(byte) == part
        }) else { return nil }

        let isPrivate = octets[0] == "10"
            || (octets[0] == "172" && (16...31).contains(Int(octets[1]) ?? -1))
            || (octets[0] == "192" && octets[1] == "168")
        guard isPrivate, let url = URL(string: address, encodingInvalidCharacters: false),
              url.host == String(parts[0]), url.user == nil, url.password == nil
        else { return nil }
        return url
    }
}
