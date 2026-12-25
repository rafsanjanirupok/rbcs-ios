import Foundation
import WebKit

/// A piece of the website's answer. Asking for something that is not there gives an empty piece, never a crash.
struct J: @unchecked Sendable {
    let raw: Any?
    init(_ raw: Any?) { self.raw = raw is NSNull ? nil : raw }
    subscript(_ key: String) -> J { J((raw as? [String: Any])?[key]) }
    subscript(_ index: Int) -> J { let l = raw as? [Any]; return J(l.flatMap { $0.indices.contains(index) ? $0[index] : nil }) }
    var s: String { (raw as? String) ?? (raw as? NSNumber)?.stringValue ?? "" }
    var text: String? { s.isEmpty ? nil : s }
    var has: Bool { raw != nil }
    var on: Bool { (raw as? NSNumber)?.boolValue ?? false }
    var i: Int { (raw as? NSNumber)?.intValue ?? Int(s) ?? 0 }
    var d: Double { (raw as? NSNumber)?.doubleValue ?? 0 }
    var list: [J] { (raw as? [Any])?.map(J.init) ?? [] }
    var map: [String: J] { (raw as? [String: Any])?.mapValues(J.init) ?? [:] }
}

/// One screen of the website, as the website told it to the app.
struct Page: Sendable {
    let path: String, title: String, web: String?
    let blocks: [J], flash: [J], all: J
    let read: Date
    init(_ j: J, read: Date = .now) {
        path = j["path"].s; title = j["title"].s; web = j["web"].text
        blocks = j["blocks"].list; flash = j["flash"].list; all = j; self.read = read
    }
}

enum Trouble: Error { case offline, signIn(J), said(String), old }

/// Talks to rbcs.rafsanjanirupok.com with the signed-in person's own session, over the same addresses as the website.
@MainActor final class Site {
    static let host = "rbcs.rafsanjanirupok.com"
    #if DEBUG
    static let address = Demo.on ? Demo.site : "https://\(host)"
    #else
    static let address = "https://\(host)"
    #endif
    static let shared = Site()
    /// The menu is sent again only when it differs from this one.
    var shellHash = ""

    private let session = URLSession(configuration: {
        let set = URLSessionConfiguration.default
        set.httpCookieStorage = .shared
        set.httpCookieAcceptPolicy = .always
        set.urlCache = nil
        set.timeoutIntervalForRequest = 25
        set.httpMaximumConnectionsPerHost = 6
        return set
    }(), delegate: OnlyHere(), delegateQueue: nil)

    struct File: Sendable { let field: String, name: String, type: String, data: Data }

    static func url(_ path: String) -> URL? {
        guard path.hasPrefix("/"), !path.hasPrefix("//") else { return nil }
        return URL(string: address + (path.components(separatedBy: "#").first ?? path))
    }

    func page(_ path: String, post fields: [(String, String)]? = nil, files: [File] = []) async throws -> (Page, Data) {
        guard let url = Self.url(path) else { throw Trouble.said(say("This page cannot be opened here.", "এই পাতা এখানে খোলা যাবে না।")) }
        var ask = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        ask.setValue("1", forHTTPHeaderField: "X-RBCS-App")
        ask.setValue("RBCSApp/2", forHTTPHeaderField: "User-Agent")
        ask.setValue(shellHash, forHTTPHeaderField: "X-RBCS-Shell")
        if let fields {
            ask.httpMethod = "POST"
            if files.isEmpty {
                ask.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                ask.httpBody = Data(fields.map { "\(Self.escape($0.0))=\(Self.escape($0.1))" }.joined(separator: "&").utf8)
            } else {
                let mark = "rbcs-" + UUID().uuidString
                ask.setValue("multipart/form-data; boundary=\(mark)", forHTTPHeaderField: "Content-Type")
                ask.httpBody = Self.parts(fields, files, mark)
            }
        }
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: ask) } catch {
            if (error as? URLError)?.code == .cancelled || Task.isCancelled { throw CancellationError() }
            throw Trouble.offline
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard let j = await Self.read(data) else { throw code >= 500 ? Trouble.said(say("The website had a problem. Try again.", "ওয়েবসাইটে সমস্যা হয়েছে। আবার চেষ্টা করুন।")) : Trouble.old }
        if j["signIn"].on { throw Trouble.signIn(j) }
        if j["status"].has, let words = j["error"].text { throw Trouble.said(words) }
        return (Page(j), data)
    }

    /// Small questions that are answered as plain JSON (scanning, linked choices).
    func json(_ path: String, headers: [String: String] = [:]) async throws -> J {
        guard let url = Self.url(path) else { throw Trouble.offline }
        var ask = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        ask.setValue("application/json", forHTTPHeaderField: "Accept")
        headers.forEach { ask.setValue($1, forHTTPHeaderField: $0) }
        guard let (data, response) = try? await session.data(for: ask) else { throw Trouble.offline }
        guard let j = await Self.read(data) else { throw Trouble.offline }
        if (response as? HTTPURLResponse)?.statusCode != 200 { throw Trouble.said(j["error"].text ?? say("Not found.", "পাওয়া যায়নি।")) }
        return j
    }

    /// Beside the thread that draws, so scrolling never catches on it.
    static func read(_ data: Data) async -> J? {
        await Task.detached(priority: .userInitiated) { (try? JSONSerialization.jsonObject(with: data)).flatMap { $0 is [String: Any] ? J($0) : nil } }.value
    }

    private static let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    static func escape(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: plain) ?? "" }

    private static func parts(_ fields: [(String, String)], _ files: [File], _ mark: String) -> Data {
        var body = Data()
        func quoted(_ s: String) -> String { s.replacingOccurrences(of: "\"", with: "%22").replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "") }
        for (name, value) in fields { body += Data("--\(mark)\r\nContent-Disposition: form-data; name=\"\(quoted(name))\"\r\n\r\n\(value)\r\n".utf8) }
        for f in files {
            body += Data("--\(mark)\r\nContent-Disposition: form-data; name=\"\(quoted(f.field))\"; filename=\"\(quoted(f.name))\"\r\nContent-Type: \(f.type)\r\n\r\n".utf8)
            body += f.data + Data("\r\n".utf8)
        }
        return body + Data("--\(mark)--\r\n".utf8)
    }

    // MARK: One sign-in for the app and for the few pages it opens as the website

    static var cookies: [HTTPCookie] { (HTTPCookieStorage.shared.cookies ?? []).filter { $0.domain.trimmingCharacters(in: ["."]) == host } }

    func toWeb() async { for c in Self.cookies { await WKWebsiteDataStore.default().httpCookieStore.setCookie(c) } }

    func fromWeb() async {
        for c in await WKWebsiteDataStore.default().httpCookieStore.allCookies() where c.domain.trimmingCharacters(in: ["."]) == Self.host { HTTPCookieStorage.shared.setCookie(c) }
    }

    func forget() async {
        Self.cookies.forEach(HTTPCookieStorage.shared.deleteCookie)
        await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        shellHash = ""
    }
}

/// The session's cookies never travel to another address.
private final class OnlyHere: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
        request.url?.host() == task.originalRequest?.url?.host() ? request : nil
    }
}
