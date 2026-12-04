import Foundation

/// Images distantes d'un message, téléchargées seulement quand l'utilisateur le demande.
/// MAiLS les télécharge lui-même (https, sans cookie ni référent) puis les intègre à la page : la vue web reste fermée au réseau.
public enum RemoteImages {
    static let maxImageBytes = 5 * 1024 * 1024
    static let maxTotalBytes = 30 * 1024 * 1024

    /// Format reconnu d'après les premiers octets, quoi qu'annonce le serveur. Rend nil pour tout le reste (SVG compris).
    public static func sniff(_ data: [UInt8]) -> String? {
        func starts(_ bytes: [UInt8], at offset: Int = 0) -> Bool {
            data.count >= offset + bytes.count && Array(data[offset..<offset + bytes.count]) == bytes
        }
        if starts([0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        if starts([0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
        if starts(Array("GIF8".utf8)) { return "image/gif" }
        if starts(Array("RIFF".utf8)), starts(Array("WEBP".utf8), at: 8) { return "image/webp" }
        if starts(Array("BM".utf8)) { return "image/bmp" }
        return nil
    }

    /// Télécharge les images (six à la fois) ; celles qui échouent restent bloquées.
    public static func load(_ urls: [String]) async -> [String: InlineImage] {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        var result: [String: InlineImage] = [:]
        var total = 0
        var pending = urls.makeIterator()
        await withTaskGroup(of: (String, InlineImage?).self) { group in
            func next() -> Bool {
                guard let address = pending.next() else { return false }
                group.addTask { (address, await fetch(address, session)) }
                return true
            }
            for _ in 0..<6 where next() {}
            while let (address, image) = await group.next() {
                if let image, total + image.data.count <= maxTotalBytes {
                    total += image.data.count
                    result[address] = image
                }
                _ = next()
            }
        }
        return result
    }

    private static func fetch(_ address: String, _ session: URLSession) async -> InlineImage? {
        guard let url = URL(string: address), url.scheme == "https" else { return nil }
        var request = URLRequest(url: url)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              data.count <= maxImageBytes
        else { return nil }
        let bytes = [UInt8](data)
        return sniff(bytes).map { InlineImage(mime: $0, data: bytes) }
    }
}
