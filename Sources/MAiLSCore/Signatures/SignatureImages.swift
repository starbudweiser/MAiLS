import AppKit
import CoreImage
import ImageIO
import Vision

/// Images d'une signature : photo cadrée (la forme est dans l'image, beaucoup de messageries ignorent les arrondis), logo.
public enum SignatureImages {
    public static func png(width: Int, height: Int, draw: (NSRect) -> Void) -> Data? {
        guard width > 0, height > 0, let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        draw(NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    /// GIF joint : `delays` en secondes, une image par valeur ; `plays` lectures puis arrêt sur la dernière.
    /// Chaque image doit être opaque, et la première complète (certaines messageries n'affichent qu'elle).
    public static func gif(width: Int, height: Int, delays: [Double], plays: Int, draw: (NSRect, Int) -> Void) -> Data? {
        let output = NSMutableData()
        guard !delays.isEmpty,
              let destination = CGImageDestinationCreateWithData(output, "com.compuserve.gif" as CFString, delays.count, nil) else { return nil }
        // Le compteur du format compte les reprises ; absent, l'image se joue une fois.
        if plays > 1 {
            CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: plays - 1]] as CFDictionary)
        }
        for (index, delay) in delays.enumerated() {
            guard let data = png(width: width, height: height, draw: { draw($0, index) }), let frame = NSBitmapImageRep(data: data)?.cgImage else { return nil }
            CGImageDestinationAddImage(destination, frame, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
        }
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    /// Image décodée à la taille utile, orientation EXIF appliquée.
    public static func load(_ data: Data, maxPixels: Int = 2400) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Rectangle à découper (origine en haut à gauche) pour un cadrage donné.
    public static func cropRect(imageWidth: Double, imageHeight: Double, crop: PhotoCrop) -> CGRect {
        let aspect = crop.shape.aspect
        var height = min(imageHeight, imageWidth / aspect) / max(1, crop.zoom)
        var width = height * aspect
        width = min(width, imageWidth)
        height = min(height, imageHeight)
        let x = min(max(crop.centerX * imageWidth - width / 2, 0), imageWidth - width)
        let y = min(max(crop.centerY * imageHeight - height / 2, 0), imageHeight - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// Image tournée (quarts de tour puis redressement, agrandie pour ne laisser aucun coin vide).
    public static func oriented(_ image: CGImage, crop: PhotoCrop) -> CGImage {
        var ci = CIImage(cgImage: image)
        let turns = ((crop.quarterTurns % 4) + 4) % 4
        if turns > 0 { ci = ci.transformed(by: CGAffineTransform(rotationAngle: -Double(turns) * .pi / 2)) }
        ci = ci.transformed(by: CGAffineTransform(translationX: -ci.extent.minX, y: -ci.extent.minY))
        let frame = ci.extent
        if crop.angle != 0 {
            let angle = -crop.angle * .pi / 180
            let ratio = max(frame.width / frame.height, frame.height / frame.width)
            let scale = abs(cos(angle)) + abs(sin(angle)) * ratio
            let transform = CGAffineTransform(translationX: frame.midX, y: frame.midY)
                .rotated(by: angle).scaledBy(x: scale, y: scale).translatedBy(x: -frame.midX, y: -frame.midY)
            ci = ci.transformed(by: transform).cropped(to: frame)
        }
        if crop.monochrome { ci = ci.applyingFilter("CIPhotoEffectMono") }
        let made = renderContext.createCGImage(ci, from: frame) ?? image
        renderContext.clearCaches()
        return made
    }

    /// Un seul contexte Core Image (en créer un par image coûte un contexte Metal et ses caches, jamais rendus).
    nonisolated(unsafe) private static let renderContext = CIContext(options: [.cacheIntermediates: false])

    /// La photo finale, aux dimensions affichées multipliées par trois.
    public static func photo(_ data: Data, crop: PhotoCrop, width: Int, height: Int, ringColor: String) -> Data? {
        guard let source = load(data) else { return nil }
        let turned = oriented(source, crop: crop)
        let rect = cropRect(imageWidth: Double(turned.width), imageHeight: Double(turned.height), crop: crop)
        guard let cut = turned.cropping(to: rect.integral) else { return nil }
        let scale = 3
        return png(width: width * scale, height: height * scale) { bounds in
            let path = outline(crop.shape, in: bounds)
            path.addClip()
            NSImage(cgImage: cut, size: bounds.size).draw(in: bounds)
            if crop.ring, let color = NSColor(hexString: ringColor) {
                color.setStroke()
                path.lineWidth = CGFloat(scale) * 6
                path.stroke()
            }
        }
    }

    /// Contour d'une forme de photo, dans un rectangle dont le rapport est déjà le bon.
    public static func outline(_ shape: PhotoShape, in r: NSRect) -> NSBezierPath {
        switch shape {
        case .round: return NSBezierPath(ovalIn: r)
        case .square: return NSBezierPath(rect: r)
        case .rounded: return NSBezierPath(roundedRect: r, xRadius: r.width * 0.16, yRadius: r.width * 0.16)
        case .portrait, .landscape: return NSBezierPath(roundedRect: r, xRadius: r.height * 0.045, yRadius: r.height * 0.045)
        case .arch:
            let radius = r.width / 2, path = NSBezierPath()
            path.move(to: NSPoint(x: r.minX, y: r.minY))
            path.line(to: NSPoint(x: r.maxX, y: r.minY))
            path.line(to: NSPoint(x: r.maxX, y: r.maxY - radius))
            path.appendArc(withCenter: NSPoint(x: r.midX, y: r.maxY - radius), radius: radius, startAngle: 0, endAngle: 180)
            path.close()
            return path
        case .hexagon:
            let path = NSBezierPath()
            let points = [(0.5, 1.0), (0.93, 0.75), (0.93, 0.25), (0.5, 0.0), (0.07, 0.25), (0.07, 0.75)]
            for (i, p) in points.enumerated() {
                let point = NSPoint(x: r.minX + r.width * p.0, y: r.minY + r.height * p.1)
                if i == 0 { path.move(to: point) } else { path.line(to: point) }
            }
            path.close()
            return path
        }
    }

    /// Logo réduit, proportions gardées ; renvoie aussi la taille affichée.
    public static func logo(_ data: Data, maxSide: Int) -> (png: Data, width: Int, height: Int)? {
        guard let image = load(data, maxPixels: maxSide * 3) else { return nil }
        let ratio = Double(maxSide) / Double(max(image.width, image.height))
        let width = max(1, Int((Double(image.width) * ratio).rounded()))
        let height = max(1, Int((Double(image.height) * ratio).rounded()))
        guard let out = png(width: width * 3, height: height * 3, draw: { NSImage(cgImage: image, size: $0.size).draw(in: $0) }) else { return nil }
        return (out, width, height)
    }

    /// Un mot ou un nom composé avec une police du Mac ; réduit s'il dépasse la largeur permise.
    public static func text(_ value: String, family: String, size: Double, weight: Int, color: String, spacing: Double,
                            uppercase: Bool, maxWidth: Int, italic: Bool = false) -> (png: Data, width: Int, height: Int)? {
        let shown = uppercase ? value.uppercased() : value
        func make(_ points: Double) -> NSAttributedString {
            let strength: NSFont.Weight = weight >= 700 ? .bold : (weight <= 300 ? .light : .regular)
            var descriptor = NSFontDescriptor(fontAttributes: [.family: family, .traits: [NSFontDescriptor.TraitKey.weight: strength]])
            if italic { descriptor = descriptor.withSymbolicTraits(.italic) }
            let font = NSFont(descriptor: descriptor, size: points) ?? .systemFont(ofSize: points, weight: strength)
            return NSAttributedString(string: shown, attributes: [
                .font: font, .foregroundColor: NSColor(hexString: color) ?? .black, .kern: spacing * points,
            ])
        }
        var string = make(size * 3)
        if string.size().width > Double(maxWidth * 3) - size { string = make(size * 3 * (Double(maxWidth * 3) - size) / string.size().width) }
        let measured = string.size()
        // Les écritures liées débordent de leur boîte : une petite marge évite de les couper.
        let margin = size * 0.12 * 3
        let width = Int(((measured.width + margin * 2) / 3).rounded(.up))
        let height = Int((measured.height / 3).rounded(.up))
        guard let out = png(width: width * 3, height: height * 3, draw: { _ in string.draw(at: NSPoint(x: margin, y: 0)) }) else { return nil }
        return (out, width, height)
    }

    /// Monogramme quand aucun logo n'est fourni.
    public static func monogram(_ text: String, side: Int, color: String) -> Data? {
        let letters = text.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
        return png(width: side * 3, height: side * 3) { bounds in
            (NSColor(hexString: color) ?? .black).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: bounds.width * 0.2, yRadius: bounds.width * 0.2).fill()
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: bounds.width * 0.42, weight: .bold), .foregroundColor: NSColor.white,
            ]
            let string = NSAttributedString(string: letters, attributes: attributes)
            let size = string.size()
            string.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
        }
    }

    /// Cadrage proposé autour du visage le plus grand (`nil` : aucun visage trouvé).
    public static func centeredOnFace(_ data: Data, crop: PhotoCrop) -> PhotoCrop? {
        guard let source = load(data) else { return nil }
        var plain = crop
        plain.monochrome = false
        let turned = oriented(source, crop: plain)
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage: turned).perform([request])
        guard let face = request.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }) else { return nil }
        var result = crop
        let box = face.boundingBox  // origine en bas à gauche
        let width = Double(turned.width), height = Double(turned.height)
        result.centerX = box.midX
        result.centerY = 1 - box.midY + box.height * 0.1
        let wanted = box.height * height * 2.2  // le visage occupe un peu moins de la moitié du cadre
        result.zoom = min(4, max(1, min(width, height) / wanted))
        return result
    }
}

extension NSColor {
    public convenience init?(hexString: String) {
        let digits = hexString.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard digits.count == 6, let value = Int(digits, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}
