import Foundation

/// Désabonnement d'une lettre d'information, à partir de `List-Unsubscribe` (RFC 2369) et de la RFC 8058.
public enum Unsubscribe {
    public enum Method: Sendable, Equatable {
        /// RFC 8058 : une requête `POST`, sans ouvrir de page.
        case oneClick(URL)
        /// Page web à ouvrir dans le navigateur.
        case page(URL)
        /// Message à préparer ; jamais envoyé sans l'utilisateur.
        case mail(Mailto)
    }

    public enum Failure: Error, Equatable {
        case status(Int)
        case network(String)
    }

    /// `loopback` : essais de la version de développement, serveur `http` sur cette machine.
    public static func method(target: String?, oneClick: Bool, loopback: Bool = false) -> Method? {
        guard let target, let url = URL(string: target), let scheme = url.scheme?.lowercased() else { return nil }
        if scheme == "mailto" { return Mailto(url).flatMap { $0.to.isEmpty ? nil : .mail($0) } }
        let host = url.host(percentEncoded: false)?.lowercased() ?? ""
        if loopback, scheme == "http", host == "127.0.0.1" { return oneClick ? .oneClick(url) : .page(url) }
        guard scheme == "https", !host.isEmpty else { return nil }
        // La requête automatique ne va jamais vers cette machine ni le réseau local : l'adresse vient de l'e-mail.
        return oneClick && isPublicName(host) && url.user == nil ? .oneClick(url) : .page(url)
    }

    static func isPublicName(_ host: String) -> Bool {
        let name = host.hasSuffix(".") ? String(host.dropLast()) : host
        guard name.contains("."), !name.contains(":") else { return false }
        if name.split(separator: ".").last?.allSatisfy(\.isNumber) == true { return false }  // adresse IP
        return !["localhost", "local", "internal", "lan", "home.arpa"].contains { name == $0 || name.hasSuffix("." + $0) }
    }

    /// Un nom public peut désigner une adresse privée : on regarde où il mène avant d'écrire.
    static func resolvesToPrivateNetwork(_ host: String) async -> Bool {
        await Task.detached(priority: .userInitiated) {
            var hints = addrinfo()
            hints.ai_socktype = SOCK_STREAM
            var list: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, nil, &hints, &list) == 0 else { return false }  // la requête échouera d'elle-même
            defer { freeaddrinfo(list) }
            var next = list
            while let entry = next {
                var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(entry.pointee.ai_addr, entry.pointee.ai_addrlen, &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0,
                   isPrivateAddress(String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)) {
                    return true
                }
                next = entry.pointee.ai_next
            }
            return false
        }.value
    }

    static func isPrivateAddress(_ address: String) -> Bool {
        let text = address.lowercased()
        if text.contains(":") {
            if text.hasPrefix("::ffff:") { return isPrivateAddress(String(text.dropFirst(7))) }
            return text == "::" || text == "::1" || ["fc", "fd", "fe8", "fe9", "fea", "feb"].contains { text.hasPrefix($0) }
        }
        let parts = text.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        switch (parts[0], parts[1]) {
        case (0, _), (10, _), (127, _), (169, 254), (192, 168): return true
        case (172, 16...31), (100, 64...127): return true
        default: return false
        }
    }

    public static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("List-Unsubscribe=One-Click".utf8)
        return request
    }

    /// Envoie la demande : ni cookie, ni identifiant, ni redirection suivie (RFC 8058).
    public static func post(_ url: URL) async throws {
        if url.scheme?.lowercased() == "https", await resolvesToPrivateNetwork(url.host(percentEncoded: false) ?? "") {
            throw Failure.network("local")
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let response: URLResponse
        do {
            (_, response) = try await session.data(for: request(url), delegate: NoRedirect())
        } catch {
            throw Failure.network(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw Failure.status(status) }
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }
}
