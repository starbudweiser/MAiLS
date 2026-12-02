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
        let aspect = crop.shape == .portrait ? 112.0 / 146.0 : 1.0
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
        return CIContext().createCGImage(ci, from: frame) ?? image
    }

    /// La photo finale, aux dimensions affichées multipliées par trois.
    public static func photo(_ data: Data, crop: PhotoCrop, width: Int, height: Int, ringColor: String) -> Data? {
        guard let source = load(data) else { return nil }
        let turned = oriented(source, crop: crop)
        let rect = cropRect(imageWidth: Double(turned.width), imageHeight: Double(turned.height), crop: crop)
        guard let cut = turned.cropping(to: rect.integral) else { return nil }
        let scale = 3
        return png(width: width * scale, height: height * scale) { bounds in
            let radius: CGFloat = switch crop.shape {
            case .round: min(bounds.width, bounds.height) / 2
            case .rounded: bounds.width * 0.16
            case .square: 0
            case .portrait: bounds.width * 0.055
            }
            let path = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
            path.addClip()
            NSImage(cgImage: cut, size: bounds.size).draw(in: bounds)
            if crop.ring, let color = NSColor(hexString: ringColor) {
                color.setStroke()
                path.lineWidth = CGFloat(scale) * 6
                path.stroke()
            }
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
    convenience init?(hexString: String) {
        let digits = hexString.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard digits.count == 6, let value = Int(digits, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}
