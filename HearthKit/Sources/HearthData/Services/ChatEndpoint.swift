import Foundation
import HearthCore

/// Where a chat service is reached, and the key it asks for, if any.
public struct ChatEndpoint: Sendable, Equatable {
    /// The address every path of the service is under.
    public let baseURL: URL
    public let key: APIKey?

    public init(baseURL: URL, key: APIKey? = nil) {
        self.baseURL = baseURL
        self.key = key
    }
}

/// A cloud provider's address was not one a key may be sent to.
public struct CloudAddressError: Error, Sendable, Equatable {
    public init() {}
}

/// Decides which addresses a cloud provider may be reached at, since each request carries the user's key.
///
/// HTTPS is always allowed. Plain HTTP is allowed only to a machine that is plainly the user's own or on their own
/// network (this device, a private or tailnet address, a name of one word, a `.local` or `.ts.net` name), where there is often no
/// certificate to be had; to anywhere else it is refused, as the key would cross the internet for anyone to read.
public enum CloudAddressPolicy {
    public enum VerdictKind: Sendable, Equatable {
        /// HTTPS.
        case secure
        /// Plain HTTP to the user's own machine or network: allowed, with a warning.
        case plainLocal
        /// Anything else.
        case refused
    }

    /// Endings of names that are only ever found on the user's own network or tailnet. Only the endings the app's
    /// transport security settings let be reached without encryption are here (`.local` by its allowance for the
    /// local network, `.ts.net` by an exception of its own): any other would be refused by the system at the
    /// moment of asking, after the page had said it was allowed.
    private static let localSuffixes = [".local", ".ts.net"]

    public static func verdict(for url: URL) -> VerdictKind {
        guard let host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty, url.user == nil, url.password == nil else {
            return .refused
        }
        let scheme = url.scheme?.lowercased()
        if scheme == "https" {
            return .secure
        }
        return scheme == "http" && isLocal(host: host) ? .plainLocal : .refused
    }

    /// Whether the host, by its form alone, is this device or on the user's own network.
    ///
    /// An address is local only if it lies in a range named here. One that is merely not out on the internet, such
    /// as a reserved or a tunnelled one, is not: where it leads is not known.
    static func isLocal(host: String) -> Bool {
        let bare = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if bare.contains(":") {
            // An IPv6 address, judged by its bytes, so that an IPv4 address carried inside one is judged as itself.
            return ipv6Bytes(of: bare).map(isLocal(ipv6:)) ?? false
        }
        // Whatever the system would read as a number is judged as the address it stands for, in every way one can
        // be written: `0x08080808`, `010.0.0.1` and `134744072` are addresses out on the internet, not names.
        var ipv4 = in_addr()
        if inet_aton(bare, &ipv4) != 0 {
            return isLocal(ipv4: withUnsafeBytes(of: ipv4) { Array($0) })
        }
        // A name of one word, such as a machine's own, is found only by the local network.
        let isOneWord = !bare.contains(".") && bare.contains(where: \.isLetter)
        return isOneWord || localSuffixes.contains { bare.hasSuffix($0) }
    }

    /// Whether the four bytes are an address of this device (127.0.0.0/8), of a private network (10.0.0.0/8,
    /// 172.16.0.0/12, 192.168.0.0/16), of the link itself (169.254.0.0/16), or of a tailnet or a carrier's own
    /// network (100.64.0.0/10).
    private static func isLocal(ipv4 bytes: [UInt8]) -> Bool {
        let first = bytes[0]
        let second = bytes[1]
        let isPrivate = first == 10 || (first == 172 && (16...31).contains(second)) || (first == 192 && second == 168)
        return first == 127 || isPrivate || (first == 169 && second == 254) || (first == 100 && (64...127).contains(second))
    }

    /// Whether the sixteen bytes are this device (`::1`), an address of the link itself (`fe80::/10`), one of a
    /// private network (`fc00::/7`), or an IPv4 address in the mapped form that is itself local.
    private static func isLocal(ipv6 bytes: [UInt8]) -> Bool {
        let leading = Array(bytes.prefix(12))
        if leading == [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF] {
            return isLocal(ipv4: Array(bytes.suffix(4)))
        }
        let isLoopback = bytes.dropLast().allSatisfy { $0 == 0 } && bytes[15] == 1
        let isLinkLocal = bytes[0] == 0xFE && bytes[1] & 0xC0 == 0x80
        return isLoopback || isLinkLocal || bytes[0] & 0xFE == 0xFC
    }

    /// The sixteen bytes of the text if it is an IPv6 address, with or without the name of the interface it is
    /// scoped to; `nil` if it is not one.
    private static func ipv6Bytes(of host: String) -> [UInt8]? {
        var ipv6 = in6_addr()
        let address = host.split(separator: "%", maxSplits: 1).first.map(String.init) ?? host
        return inet_pton(AF_INET6, address, &ipv6) == 1 ? withUnsafeBytes(of: ipv6) { Array($0) } : nil
    }
}

extension ChatEndpoint {
    /// A request to a path under the address with the given headers, which are where the key goes. Thrown as a
    /// `CloudAddressError` when the address is not one a key may be sent to, so no request to it is ever made.
    func request(path: String, query: [URLQueryItem] = [], headers: [String: String], body: Data? = nil) throws -> URLRequest {
        guard CloudAddressPolicy.verdict(for: baseURL) != .refused else {
            throw CloudAddressError()
        }
        var url = baseURL.appending(path: path)
        if !query.isEmpty {
            url.append(queryItems: query)
        }
        var request = URLRequest(url: url)
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body
        // Neither the key nor what it unlocked is kept in a cache or sent along with cookies.
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.httpShouldHandleCookies = false
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return request
    }
}
