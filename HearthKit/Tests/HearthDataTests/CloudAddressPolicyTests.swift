import Foundation
import HearthCore
@testable import HearthData
import Testing

/// Which addresses a key may be sent to, how a key keeps itself from being written out, and how a line of a
/// streamed reply is read.
struct CloudAddressPolicyTests {
    @Test(arguments: [
        "https://api.example.com/v1", "https://203.0.113.9/v1", "HTTPS://Example.com", "https://my-server.local:8080/v1"
    ])
    func `HTTPS is allowed to anywhere`(address: String) throws {
        #expect(CloudAddressPolicy.verdict(for: try #require(URL(string: address))) == .secure)
    }

    @Test(arguments: [
        "http://localhost:11434/v1", "http://127.0.0.1:8080", "http://[::1]:8080/v1", "http://10.0.0.5/v1", "http://172.16.4.2/v1",
        "http://192.168.1.20:1234/v1", "http://169.254.10.1/v1", "http://100.64.0.1:8000/v1", "http://[fd7a:115c:a1e0::1]/v1",
        "http://[fe80::1]/v1", "http://my-mac.local:1234/v1", "http://server.tail1234.ts.net/v1", "http://my-server:8000/v1",
        "http://0x7f000001/v1", "http://127.1/v1", "http://[::ffff:192.168.1.20]/v1"
    ])
    func `plain HTTP is allowed, with a warning, to this device and the user's own network`(address: String) throws {
        #expect(CloudAddressPolicy.verdict(for: try #require(URL(string: address))) == .plainLocal)
    }

    @Test(arguments: [
        "http://api.example.com/v1", "http://8.8.8.8/v1", "http://172.32.0.1/v1", "http://100.128.0.1/v1", "http://[2606:4700::1111]/v1",
        "http://134744072/v1", "http://example.com.evil.net/v1", "http://notlocal.example/v1", "ftp://localhost/v1", "ws://localhost/v1",
        "https://user:secret@example.com/v1", "http://user@localhost/v1", "file:///etc/hosts"
    ])
    func `plain HTTP to anywhere else, and every other kind of address, is refused`(address: String) throws {
        #expect(CloudAddressPolicy.verdict(for: try #require(URL(string: address))) == .refused)
    }

    @Test(arguments: [
        "http://0x08080808/v1", "http://0x8.0x8.0x8.0x8/v1", "http://010.010.010.010/v1", "http://8.8.2056/v1", "http://8.526344/v1",
        "http://[::ffff:8.8.8.8]/v1", "http://[::ffff:808:808]/v1", "http://[64:ff9b::808:808]/v1"
    ])
    func `an address out on the internet is refused however its number is written`(address: String) throws {
        #expect(CloudAddressPolicy.verdict(for: try #require(URL(string: address))) == .refused)
    }

    @Test(arguments: [
        "http://[2002:a00:1::1]/v1", "http://[2001:0:4136:e378::1]/v1", "http://240.0.0.1/v1", "http://198.18.0.1/v1", "http://0.0.0.0/v1",
        "http://0.1.2.3/v1", "http://224.0.0.1/v1", "http://192.0.0.8/v1", "http://[64:ff9b::a00:1]/v1",
        "http://[::]/v1", "http://[ff02::1]/v1", "http://[::ffff:198.18.0.1]/v1"
    ])
    func `plain HTTP is refused to an address that is merely doubtful, not plainly the user's own`(address: String) throws {
        #expect(CloudAddressPolicy.verdict(for: try #require(URL(string: address))) == .refused)
    }

    @Test(arguments: ["http://nas.lan/v1", "http://box.home.arpa/v1", "http://dev.localhost/v1", "http://db.internal/v1"])
    func `plain HTTP is refused to a name the app's transport security settings would not let it reach`(address: String) throws {
        #expect(CloudAddressPolicy.verdict(for: try #require(URL(string: address))) == .refused)
    }

    @Test func `every name allowed plain HTTP is one the app's transport security settings allow`() throws {
        let plist = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../App/Info.plist").standardizedFileURL
        let info = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil) as? [String: Any])
        let security = try #require(info["NSAppTransportSecurity"] as? [String: Any])
        let exceptions = try #require(security["NSExceptionDomains"] as? [String: [String: Any]])

        // The local network's allowance covers addresses, names of one word and `.local`; any other name needs an
        // exception of its own, for itself and what is under it.
        #expect(security["NSAllowsLocalNetworking"] as? Bool == true)
        #expect(exceptions["ts.net"]?["NSExceptionAllowsInsecureHTTPLoads"] as? Bool == true)
        #expect(exceptions["ts.net"]?["NSIncludesSubdomains"] as? Bool == true)
        for ending in ["lan", "internal", "home.arpa", "localhost"] where exceptions[ending] == nil {
            #expect(!CloudAddressPolicy.isLocal(host: "box.\(ending)"))
        }
    }

    @Test func `a key shows nothing of itself however it is written out`() throws {
        struct Holder {
            let key: APIKey?
            let name = "holder"
        }
        let secret = "sk-made-up-for-tests-0000wxyz"
        let key = try #require(APIKey("  \(secret)\n"))
        let holder = Holder(key: key)
        var dumped = ""
        dump(holder, to: &dumped)

        let writings = [
            String(describing: key), String(reflecting: key), "\(key)", String(describing: holder), String(reflecting: holder), "\(holder)",
            String(describing: Optional(key)), String(describing: [key]), dumped, String(describing: Mirror(reflecting: key).children.map(\.value))
        ]

        #expect(writings.allSatisfy { !$0.contains(secret) && !$0.contains("wxyz") })
        #expect(key.revealed == secret)
        #expect(key.hint == "wxyz")
        #expect(key.scrubbing("Incorrect key \(secret) given") == "Incorrect key … given")
    }

    @Test func `a short key shows none of its characters, and an empty or broken one is no key`() throws {
        #expect(try #require(APIKey("short-key")).hint.isEmpty)
        // Four characters of fewer than twenty would be too large a part of the key to show.
        #expect(try #require(APIKey("sk-0123456789abcdef")).hint.isEmpty)
        #expect(try #require(APIKey("sk-0123456789abcdefg")).hint == "defg")
        // No header carries anything but printable ASCII, and no key has it.
        #expect(APIKey("sk-ключ-0000-made-up-wxyz") == nil)
        #expect(APIKey("sk-made-up\u{00A0}0000wxyz") == nil)
        #expect(APIKey("sk-made-up-😀-0000wxyz") == nil)
        #expect(APIKey("   ") == nil)
        #expect(APIKey("") == nil)
        #expect(APIKey("two words") == nil)
        #expect(APIKey("line\nbreak") == nil)
        #expect(APIKey("tab\there") == nil)
    }

    @Test func `a line of a stream is its data, the end, or nothing to read`() {
        #expect(ServerSentLine(#"data: {"a":1}"#) == .data(#"{"a":1}"#))
        #expect(ServerSentLine(#"data:{"a":1}"#) == .data(#"{"a":1}"#))
        #expect(ServerSentLine("data: [DONE]") == .done)
        #expect(ServerSentLine(": keep-alive") == .skipped)
        #expect(ServerSentLine("event: message_start") == .skipped)
        #expect(ServerSentLine("data:") == .skipped)
        #expect(ServerSentLine("retry: 1000") == .skipped)
        #expect(ServerSentLine("") == .skipped)
    }

    @Test func `a redirect is never followed`() async throws {
        let url = try #require(URL(string: "https://provider.invalid/v1/models"))
        let elsewhere = try #require(URL(string: "https://elsewhere.invalid/v1/models"))
        let response = try #require(HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: ["Location": elsewhere.absoluteString]))
        let session = URLSession.cloud()
        let task = session.dataTask(with: url)

        let followed = await withCheckedContinuation { continuation in
            RedirectRefuser().urlSession(session, task: task, willPerformHTTPRedirection: response, newRequest: URLRequest(url: elsewhere)) { request in
                continuation.resume(returning: request)
            }
        }

        #expect(followed == nil)
        #expect(session.configuration.urlCache == nil && !session.configuration.httpShouldSetCookies)
    }
}
