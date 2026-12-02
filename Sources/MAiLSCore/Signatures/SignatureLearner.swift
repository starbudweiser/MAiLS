import CoreGraphics
import Foundation
import Vision

/// Ce qui a été compris d'un exemple. Seule la mise en forme est reprise, jamais les textes, la photo ou le logo.
public struct LearnedStyle: Sendable, Equatable {
    public var recipe: StyleRecipe
    public var hasPhoto = false
    public var hasNetworks = false
    public var hasBanner = false
    public var colors: [String] = []
    public init(recipe: StyleRecipe = StyleRecipe()) { self.recipe = recipe }
}

public enum SignatureLearner {
    // MARK: HTML (aucun script n'est exécuté, rien n'est chargé)

    /// Les tableaux d'une page qui ressemblent à une signature (ils contiennent une adresse ou un numéro).
    public static func candidates(in html: String, limit: Int = 6) -> [(html: String, preview: String)] {
        let clean = strip(html)
        var starts: [String.Index] = []
        var found: [String] = []
        guard let re = try? NSRegularExpression(pattern: "<(/?)table\\b[^>]*>", options: .caseInsensitive) else { return [] }
        for match in re.matches(in: clean, range: NSRange(clean.startIndex..., in: clean)) {
            guard let whole = Range(match.range, in: clean), let slash = Range(match.range(at: 1), in: clean) else { continue }
            if clean[slash].isEmpty { starts.append(whole.lowerBound) }
            else if let start = starts.popLast() {
                let block = String(clean[start..<whole.upperBound])
                if starts.count <= 1, block.count < 20_000 { found.append(block) }
            }
        }
        var seen = Set<String>()
        return found.compactMap { block -> (String, String)? in
            let text = HTMLText.convert(block).text.split(whereSeparator: \.isNewline).joined(separator: " · ")
            guard text.count > 10, text.count < 500,
                  text.contains("@") || text.range(of: "\\d[\\d .-]{7,}\\d", options: .regularExpression) != nil,
                  seen.insert(text).inserted else { return nil }
            return (block, String(text.prefix(120)))
        }.prefix(limit).map { $0 }
    }

    private static func strip(_ html: String) -> String {
        html.replacingOccurrences(of: "(?is)<(script|noscript|style|svg)\\b.*?</\\1>|<!--.*?-->", with: "", options: .regularExpression)
    }

    public static func learn(html: String) -> LearnedStyle? {
        let clean = strip(html)
        let lower = clean.lowercased()
        guard lower.contains("<table") || lower.contains("<div") || lower.contains("<p") else { return nil }
        var counts: [String: Int] = [:]
        for match in matches("#[0-9a-f]{6}\\b|rgb\\(\\s*\\d+\\s*,\\s*\\d+\\s*,\\s*\\d+\\s*\\)", in: lower) {
            let hex: String
            if match.hasPrefix("#") {
                hex = match
            } else {
                let values = match.split { !$0.isNumber }.compactMap { Int($0) }
                guard values.count == 3 else { continue }
                hex = String(format: "#%02x%02x%02x", min(255, values[0]), min(255, values[1]), min(255, values[2]))
            }
            counts[hex, default: 0] += 1
        }
        let colored = counts.filter { saturation($0.key) > 0.25 }.sorted { ($0.value, $0.key) > ($1.value, $1.key) }.map(\.key)
        let darkBackground = !matches("background(-color)?\\s*:\\s*#(0|1|2)[0-9a-f]{5}", in: lower).isEmpty
        let images = matches("<img\\b[^>]*>", in: lower)
        let roundPhoto = images.contains { $0.contains("border-radius") && ($0.contains("50%") || $0.contains("999")) }
        var style = LearnedStyle()
        style.hasPhoto = images.contains { image in
            matches("width\\s*[=:]\\s*[\"']?(\\d+)", in: image).first.flatMap { Int($0.filter(\.isNumber)) }.map { $0 >= 56 && $0 <= 180 } ?? false
        }
        style.hasNetworks = matches("https?://[^\\s\"'<>]+", in: lower).contains { SocialNetwork.detect($0) != nil }
        style.hasBanner = images.contains { image in
            matches("width\\s*[=:]\\s*[\"']?(\\d+)", in: image).first.flatMap { Int($0.filter(\.isNumber)) }.map { $0 >= 300 } ?? false
        }
        let layout: SignatureLayout
        if darkBackground { layout = .nuit }
        else if !matches("<td\\b[^>]*(bgcolor|background(-color)?\\s*:)[^>]*>", in: lower).isEmpty { layout = .aplat }
        else if !matches("border-left\\s*:\\s*\\d", in: lower).isEmpty { layout = style.hasPhoto ? .portrait : .colonnes }
        else if style.hasBanner { layout = style.hasPhoto ? .vitrine : .campagne }
        else if style.hasPhoto { layout = .vitrine }
        else if lower.components(separatedBy: "<tr").count <= 3 { layout = .compact }
        else { layout = .colonnes }
        style.recipe = StyleRecipe(layout: layout)
        style.recipe.serif = !matches("font-family\\s*:[^;\"]*(georgia|times|garamond|, ?serif)", in: lower).isEmpty
        if roundPhoto { style.recipe.iconStyle = .round }
        apply(colored, to: &style)
        return style
    }

    // MARK: Image ou capture

    public static func learn(image data: Data) -> LearnedStyle? {
        guard let image = SignatureImages.load(data, maxPixels: 1600) else { return nil }
        let textRequest = VNRecognizeTextRequest()
        textRequest.recognitionLevel = .fast
        let faceRequest = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage: image).perform([textRequest, faceRequest])
        let boxes = textRequest.results?.map(\.boundingBox) ?? []
        let face = faceRequest.results?.max { $0.boundingBox.width < $1.boundingBox.width }?.boundingBox
        let palette = dominantColors(image)
        var style = LearnedStyle()
        style.hasPhoto = face != nil
        let textLeft = boxes.map(\.minX).min() ?? 0
        let dark = palette.background.map { luminance($0) < 0.25 } ?? false
        let layout: SignatureLayout
        if dark { layout = .nuit }
        else if let face, face.midX < textLeft + 0.1 { layout = .vitrine }
        else if face != nil { layout = .pied }
        else if boxes.count <= 3 { layout = .compact }
        else { layout = textLeft > 0.2 ? .colonnes : .compact }
        style.recipe = StyleRecipe(layout: layout)
        apply(palette.accents, to: &style)
        return style
    }

    private static func apply(_ colors: [String], to style: inout LearnedStyle) {
        style.colors = Array(colors.prefix(3))
        // La couleur principale doit rester lisible sur fond blanc.
        if let accent = colors.first(where: { luminance($0) < 0.55 }) { style.recipe.accent = accent }
        if let other = colors.first(where: { $0 != style.recipe.accent }) { style.recipe.secondary = other }
    }

    private static func dominantColors(_ image: CGImage) -> (background: String?, accents: [String]) {
        let side = 96
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return (nil, []) }
        var counts: [Int: (count: Int, r: Int, g: Int, b: Int)] = [:]
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
            let key = (r >> 5) << 6 | (g >> 5) << 3 | (b >> 5)
            let old = counts[key] ?? (0, 0, 0, 0)
            counts[key] = (old.count + 1, old.r + r, old.g + g, old.b + b)
        }
        let sorted = counts.values.sorted { $0.count > $1.count }.map { entry in
            (String(format: "#%02x%02x%02x", entry.r / entry.count, entry.g / entry.count, entry.b / entry.count), entry.count)
        }
        let accents = sorted.filter { saturation($0.0) > 0.35 && $0.1 > side * side / 400 }.map(\.0)
        return (sorted.first?.0, accents)
    }

    static func saturation(_ hex: String) -> Double {
        let (r, g, b) = channels(hex)
        let high = max(r, g, b), low = min(r, g, b)
        return high == 0 ? 0 : (high - low) / high
    }

    static func luminance(_ hex: String) -> Double {
        let (r, g, b) = channels(hex)
        return 0.299 * r + 0.587 * g + 0.114 * b
    }

    private static func channels(_ hex: String) -> (Double, Double, Double) {
        let v = Int(hex.dropFirst(), radix: 16) ?? 0
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        return re.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }
}
