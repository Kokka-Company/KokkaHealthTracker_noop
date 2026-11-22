import Foundation

/// Security boundary for the user-supplied push destination, applied before any DNS or HTTP.
///
/// HTTPS may point anywhere. Plain HTTP is accepted only for a numeric loopback, RFC 1918, IPv4/IPv6
/// link-local or IPv6 ULA literal — never a hostname (including `.local`), so a DNS answer can never
/// turn an allowed cleartext destination into a public one. User info and fragments are refused.
public enum PushEndpointPolicy {
    public enum Problem: String, Error, Equatable, Sendable {
        case malformedURL, unsupportedScheme, userInfoNotAllowed, fragmentNotAllowed
        case missingHost, invalidPort, httpRequiresLocalAddress
    }

    public struct Endpoint: Equatable, Sendable {
        /// Normalized URL: lowercase scheme and host, default port dropped, empty path → "/".
        public let normalized: String
        public let url: URL
    }

    public static func validate(_ raw: String) -> Result<Endpoint, Problem> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let comps = URLComponents(string: trimmed) else { return .failure(.malformedURL) }
        guard let scheme = comps.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return .failure(.unsupportedScheme)
        }
        if comps.user != nil || comps.password != nil { return .failure(.userInfoNotAllowed) }
        if comps.fragment != nil { return .failure(.fragmentNotAllowed) }
        guard var host = comps.percentEncodedHost?.lowercased(), !host.isEmpty else { return .failure(.missingHost) }
        if host.hasPrefix("[") && host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if let port = comps.port, !(1...65535).contains(port) { return .failure(.invalidPort) }

        let isV6 = host.contains(":")
        if scheme == "http" {
            let local: Bool
            if isV6 {
                local = parseIPv6(host).map(isLocalIPv6) ?? false
            } else {
                local = parseIPv4(host).map(isLocalIPv4) ?? false
            }
            guard local else { return .failure(.httpRequiresLocalAddress) }
        } else if isV6, parseIPv6(host) == nil {
            return .failure(.missingHost)
        }

        let defaultPort = (scheme == "https" && comps.port == 443) || (scheme == "http" && comps.port == 80)
        var authority = isV6 ? "[\(host)]" : host
        if let port = comps.port, !defaultPort { authority += ":\(port)" }
        let path = comps.percentEncodedPath.isEmpty ? "/" : comps.percentEncodedPath
        var normalized = "\(scheme)://\(authority)\(path)"
        if let query = comps.percentEncodedQuery { normalized += "?\(query)" }
        guard let url = URL(string: normalized) else { return .failure(.malformedURL) }
        return .success(Endpoint(normalized: normalized, url: url))
    }

    /// Strict dotted-quad: exactly four decimal octets, no leading zeros, no shorthand forms.
    static func parseIPv4(_ host: String) -> [UInt8]? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var out: [UInt8] = []
        for p in parts {
            guard !p.isEmpty, p.count <= 3, p.allSatisfy({ $0.isASCII && $0.isNumber }),
                  !(p.count > 1 && p.first == "0"), let v = UInt8(p) else { return nil }
            out.append(v)
        }
        return out
    }

    static func isLocalIPv4(_ b: [UInt8]) -> Bool {
        b[0] == 127 || b[0] == 10 || (b[0] == 172 && (16...31).contains(b[1]))
            || (b[0] == 192 && b[1] == 168) || (b[0] == 169 && b[1] == 254)
    }

    /// RFC 4291 text form, including `::` compression and a trailing embedded IPv4. Zone IDs are refused.
    static func parseIPv6(_ host: String) -> [UInt8]? {
        guard !host.contains("%"), host.count <= 45 else { return nil }
        var text = Substring(host)
        var tailV4: [UInt8] = []
        if let lastColon = text.lastIndex(of: ":"), text[text.index(after: lastColon)...].contains(".") {
            guard let v4 = parseIPv4(String(text[text.index(after: lastColon)...])) else { return nil }
            tailV4 = v4
            text = text[...lastColon]
            if text.hasSuffix(":") && !text.hasSuffix("::") { text = text.dropLast() }
        }
        func groups(_ s: Substring) -> [UInt16]? {
            if s.isEmpty { return [] }
            var out: [UInt16] = []
            for g in s.split(separator: ":", omittingEmptySubsequences: false) {
                guard !g.isEmpty, g.count <= 4, let v = UInt16(g, radix: 16) else { return nil }
                out.append(v)
            }
            return out
        }
        let needed = tailV4.isEmpty ? 8 : 6
        var words: [UInt16]
        if let range = text.range(of: "::") {
            guard let head = groups(text[..<range.lowerBound]), let tail = groups(text[range.upperBound...]),
                  !text[range.upperBound...].contains("::"), head.count + tail.count < needed else { return nil }
            words = head + Array(repeating: 0, count: needed - head.count - tail.count) + tail
        } else {
            guard let all = groups(text), all.count == needed else { return nil }
            words = all
        }
        var bytes: [UInt8] = []
        for w in words { bytes.append(UInt8(w >> 8)); bytes.append(UInt8(w & 0xff)) }
        bytes.append(contentsOf: tailV4)
        return bytes.count == 16 ? bytes : nil
    }

    static func isLocalIPv6(_ b: [UInt8]) -> Bool {
        if b[0..<15].allSatisfy({ $0 == 0 }) && b[15] == 1 { return true }          // ::1 loopback
        if b[0] == 0xfe && (b[1] & 0xc0) == 0x80 { return true }                     // fe80::/10 link-local
        if (b[0] & 0xfe) == 0xfc { return true }                                     // fc00::/7 ULA
        if b[0..<10].allSatisfy({ $0 == 0 }) && b[10] == 0xff && b[11] == 0xff {     // ::ffff:a.b.c.d
            return isLocalIPv4(Array(b[12..<16]))
        }
        return false
    }
}
