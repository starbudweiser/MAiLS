import AppKit

/// Les modèles ajoutés en décembre 2026 (maquette `maquettes/signatures_design.html`).
/// Les décors sont des images jointes ; les coordonnées restent du vrai texte.
extension SignatureRenderer {
    private static let muted = "#8a8d93"

    private var initials: String { profile.name.split(separator: " ").prefix(2).compactMap { $0.first(where: \.isLetter) }.map(String.init).joined().uppercased() }
    private var surname: String {
        let parts = profile.name.split(separator: " ")
        return parts.count > 1 ? parts.dropFirst().joined(separator: " ") : profile.name
    }
    private var forename: String { profile.name.split(separator: " ").first.map(String.init) ?? "" }

    /// Coordonnées avec une lettre repère (T, M, E, W, A), ou nues.
    private func list(_ color: String, labels: Bool = true, size: Double = 11.5, font: String = "") -> String {
        let letters = ["phone": "T", "mobile": "M", "mail": "E", "web": "W", "calendar": "R", "place": "A"]
        let css = (contactCSS.isEmpty ? font : contactCSS) + "font-size:\(contactSize(size))px;color:\(color);white-space:nowrap;padding:1px 0"
        var rows = ""
        for item in contacts {
            let label = labels ? "<td width=\"18\" style=\"\(css);font-weight:bold;color:\(accent)\">\(letters[item.glyph] ?? "")</td>" : ""
            rows += "<tr>\(label)<td style=\"\(css)\">\(anchor(item.url, Self.escape(item.value), color: color))</td></tr>"
        }
        return mark(.contact, "<table cellpadding=\"0\" cellspacing=\"0\" border=\"0\">\(rows)</table>")
    }

    /// Les mêmes sur deux lignes.
    private func duo(_ color: String, font: String = "") -> String {
        let css = (contactCSS.isEmpty ? font : contactCSS) + "font-size:\(contactSize(11.5))px;color:\(color);line-height:1.5"
        let parts = contacts.map { anchor($0.url, Self.escape($0.value), color: color) }
        let half = (parts.count + 1) / 2
        let first = parts.prefix(half).joined(separator: " &nbsp;·&nbsp; "), second = parts.dropFirst(half).joined(separator: " &nbsp;·&nbsp; ")
        return mark(.contact, "<div style=\"\(css)\">\(first)\(second.isEmpty ? "" : "<br>\(second)")</div>")
    }

    private mutating func dots(_ column: Bool = false, fill: String? = nil, glyph: String? = nil) -> String {
        let links = profile.networks.filter { !$0.url.isEmpty }
        guard !links.isEmpty else { return "" }
        var cells: [String] = []
        for item in links {
            let design = SignatureIcon(glyph: item.network.rawValue, size: 21, color: glyph ?? paper, background: fill ?? accent)
            cells.append(anchor(item.url, icon(design, alt: item.network.title), color: accent))
        }
        let body = column
            ? cells.map { "<tr><td style=\"padding:2px 0\">\($0)</td></tr>" }.joined()
            : "<tr>" + cells.map { "<td style=\"padding:0 5px 0 0\">\($0)</td>" }.joined() + "</tr>"
        return "<table cellpadding=\"0\" cellspacing=\"0\" border=\"0\">\(body)</table>"
    }

    /// Image de décor, dessinée en triple définition.
    private mutating func art(_ id: String, _ width: Int, _ height: Int, alt: String = "", element: Element? = nil, _ draw: (NSRect, CGFloat) -> Void) -> String {
        let data = SignatureImages.png(width: width * 3, height: height * 3) { draw($0, 3) }
        let tag = image("d-\(id)", data, width: width, height: height, alt: alt)
        return element.map { mark($0, tag) } ?? tag
    }

    /// Décor qui bouge si l'animation est permise, sinon sa première image en PNG.
    private mutating func moving(_ id: String, _ width: Int, _ height: Int, alt: String = "", element: Element? = nil,
                                 delays: [Double], plays: Int = 1, _ draw: (NSRect, CGFloat, Int) -> Void) -> String {
        guard recipe.isAnimated else { return art(id, width, height, alt: alt, element: element) { draw($0, $1, 0) } }
        // Double définition : au triple, un GIF serait trop lourd à joindre.
        let data = SignatureImages.gif(width: width * 2, height: height * 2, delays: delays, plays: plays) { draw($0, 2, $1) }
        let tag = image("g-\(id)", data, width: width, height: height, alt: alt)
        return element.map { mark($0, tag) } ?? tag
    }

    private func ns(_ hex: String) -> NSColor { NSColor(hexString: hex) ?? .black }

    private func small(_ value: String, color: String, size: Double = 9, style: String = "") -> String {
        "<div style=\"font-size:\(size)px;font-weight:bold;letter-spacing:1.6px;text-transform:uppercase;color:\(color);\(style)\">\(Self.escape(value))</div>"
    }

    private func sheet(_ inner: String, width: Int = 540, style: String = "") -> String {
        table(cell(inner, "padding:0"), width: width, style: "background:\(paper);color:\(ink);\(style)")
    }

    mutating func extraBody() -> String {
        switch recipe.layout {
        case .partage:
            let identity = nameBlock(20, ink) + jobBlock(11, accent, css: "font-weight:bold;", style: "margin:2px 0 6px") + list(ink)
            let mono = logo(64)
            let top = cell(photo(80), "width:1%;padding-right:18px;vertical-align:middle") + cell(identity) + "<td align=\"right\" style=\"vertical-align:middle\">\(mono)</td>"
            let bottom = "<div style=\"border-top:1px solid #dddddd;margin-top:8px;padding-top:8px\">\(dots(glyph: "#ffffff"))</div>"
            return wrap(sheet(table(top, width: 520) + bottom, style: "padding:8px"))
        case .etiquettes:
            let identity = nameBlock(22, ink, css: "font-family:Georgia,serif;") + jobBlock(11, accent, style: "margin:2px 0 6px")
                + list(ink) + "<div style=\"margin-top:8px\">\(dots(glyph: "#ffffff"))</div>"
            let cells = cell(photo(92), "padding-right:16px;vertical-align:middle")
                + "<td width=\"3\" style=\"background:\(accent);font-size:0\">&nbsp;</td>" + cell(identity, "padding-left:16px;vertical-align:middle")
            return wrap(sheet(table(cells), width: 480, style: "padding:8px"))
        case .filets:
            let identity = nameBlock(18, ink, maxWidth: 170) + jobBlock(11, accent, maxWidth: 170, style: "margin-top:3px")
                + "<div style=\"margin-top:7px\">\(dots(glyph: "#ffffff"))</div>"
            let cells = cell(photo(64), "width:1%;padding-right:16px;vertical-align:middle") + cell(identity, "width:176px;vertical-align:middle")
                + cell(list(ink, labels: false), "border-left:1px solid #dddddd;padding-left:16px;vertical-align:middle")
            return wrap(table(cells, width: 540, style: "background:\(paper);border-top:2px solid \(accent);border-bottom:2px solid \(accent);padding:\(8 + air)px 0"))
        case .rendezvous:
            let identity = nameBlock(20, ink) + jobBlock(11, accent, css: "font-weight:bold;", style: "margin:2px 0 5px") + duo(ink)
            let top = table(cell(photo(78), "padding-right:18px;vertical-align:middle") + cell(identity))
            return wrap(sheet(top + banner(520), style: "padding:8px"))
        case .pellicule: return pellicule()
        case .viseur: return viseur()
        case .une:
            let head = nameBlock(54, ink, family: "Didot", uppercase: true, maxWidth: 520, value: surname)
            let strip = "<table cellpadding=\"0\" cellspacing=\"0\" border=\"0\" width=\"520\" style=\"border-top:3px solid \(ink);border-bottom:1px solid \(ink)\"><tr>"
                + "<td style=\"padding:4px 0\">\(small(forename, color: ink))</td><td align=\"center\">\(small(profile.company, color: ink))</td>"
                + "<td align=\"right\">\(small("N° 01", color: accent))</td></tr></table>"
            let right = jobBlock(21, accent, css: "font-family:Georgia,serif;font-style:italic;", family: "Didot", maxWidth: 380, style: "margin-bottom:10px")
                + list(ink) + "<div style=\"margin-top:9px\">\(dots(fill: ink))</div>"
            let columns = table(cell(photo(118), "padding-right:16px;vertical-align:top") + cell(right, "vertical-align:top"), style: "margin-top:10px")
            return wrap(sheet(head + strip + columns, style: "padding:8px"))
        case .billet: return billet()
        case .clap: return clap()
        case .planche: return planche()
        case .instantane: return instantane()
        case .suisse:
            let letters = "<div style=\"font-size:58px;line-height:50px;font-weight:bold;letter-spacing:-3px;color:#ffffff\">\(initials.map(String.init).joined(separator: "<br>"))</div>"
            let identity = nameBlock(27, ink, css: "font-weight:bold;", spacing: -0.03, maxWidth: 240)
                + jobBlock(11, accent, css: "font-weight:bold;", maxWidth: 240, style: "margin:5px 0 8px")
                + "<div style=\"border-top:1px solid \(ink);padding-top:6px\">\(list(ink, labels: false, size: 10.5))</div>"
            let cells = "<td width=\"64\" align=\"center\" valign=\"bottom\" style=\"background:\(accent);padding:10px 8px\">\(letters)</td>"
                + cell(photo(118, monochrome: true), "vertical-align:top") + cell(identity, "padding:\(8 + air)px 0 \(air)px 16px;vertical-align:top")
            return wrap(table(cells, style: "background:\(paper);border-top:6px solid \(ink)"))
        case .formes: return formes()
        case .monogramme:
            let mono = SignatureImages.text(initials, family: "Didot", size: 38, weight: 400, color: accent, spacing: -0.08, uppercase: true, maxWidth: 160, italic: true)
            let head = mono.map { image("d-mono", $0.png, width: $0.width, height: $0.height, alt: initials) } ?? ""
            let name = nameBlock(22, ink, family: "Baskerville", spacing: 0.14, uppercase: true, maxWidth: 420, style: "margin-top:6px")
            let job = jobBlock(11, accent, css: "font-family:Georgia,serif;font-style:italic;", style: "margin:4px 0 9px")
            let columns = table(cell(photo(72), "padding-right:16px;vertical-align:middle")
                + cell(list(ink, labels: false, font: "font-family:Georgia,serif;"), "border-left:1px solid \(accent);padding-left:16px;vertical-align:middle;text-align:left"))
            let center = { (inner: String) in "<table cellpadding=\"0\" cellspacing=\"0\" border=\"0\" align=\"center\" style=\"margin:0 auto\"><tr><td align=\"center\">\(inner)</td></tr></table>" }
            let content = center(head) + center(name) + center(job) + center(columns)
            return wrap(table(cell(content, "padding:\(12 + air)px 12px;border:1px solid \(accent)"), width: 480, style: "background:\(paper);border:1px solid \(accent);padding:4px"))
        case .paraphe:
            let me = self
            let name = nameBlock(52, accent, css: "font-family:'Snell Roundhand','Apple Chancery',cursive;", family: "Snell Roundhand", maxWidth: 500)
            // Complet, puis effacé et retracé une fois.
            let progress: [Double] = [1] + (0...12).map { Double($0) / 12 }
            let flourish = moving("flourish", 420, 22, delays: [0.8] + Array(repeating: 0.09, count: 12) + [1]) { bounds, k, step in
                me.ns(me.paper).setFill()
                bounds.fill()
                let path = NSBezierPath()
                let y = { (v: CGFloat) in bounds.height - v * k }
                path.move(to: NSPoint(x: 2 * k, y: y(14)))
                path.curve(to: NSPoint(x: 260 * k, y: y(9)), controlPoint1: NSPoint(x: 80 * k, y: y(3)), controlPoint2: NSPoint(x: 190 * k, y: y(2)))
                path.curve(to: NSPoint(x: 414 * k, y: y(6)), controlPoint1: NSPoint(x: 330 * k, y: y(16)), controlPoint2: NSPoint(x: 350 * k, y: y(18)))
                path.curve(to: NSPoint(x: 274 * k, y: y(21)), controlPoint1: NSPoint(x: 374 * k, y: y(22)), controlPoint2: NSPoint(x: 324 * k, y: y(26)))
                path.lineWidth = 1.6 * k
                path.lineCapStyle = .round
                guard progress[step] > 0 else { return }
                if progress[step] < 1 {
                    // Longueur approchée des trois courbes, en points.
                    let length = 720 * k
                    path.setLineDash([length * progress[step], length * 2], count: 2, phase: 0)
                }
                me.ns(me.accent).setStroke()
                path.stroke()
            }
            let identity = jobBlock(12, ink, css: "font-weight:bold;") + "<div style=\"margin-top:4px\">\(duo(ink))</div>"
            let row = table(cell(photo(70), "padding-right:14px;vertical-align:middle") + cell(identity))
            return wrap(sheet(name + flourish + "<div style=\"margin-top:6px\">\(row)</div>", style: "padding:8px"))
        case .console: return console()
        default:
            return wrap(sheet(nameBlock(18, ink) + jobBlock(12, accent) + duo(ink), style: "padding:10px"))
        }
    }

    private mutating func pellicule() -> String {
        let me = self
        let holes = moving("perfo", 512, 9, delays: Array(repeating: 0.2, count: 6), plays: 3) { bounds, k, frame in
            me.ns(me.paper).setFill()
            bounds.fill()
            me.ns(me.ink).withAlphaComponent(0.85).setFill()
            // Un pas de 18 points en six images ; la bande reste pleine aux deux bouts.
            var x = (4 + CGFloat(frame) * 3 - 18) * k
            while x < bounds.width {
                NSBezierPath(roundedRect: NSRect(x: x, y: 0, width: 10 * k, height: bounds.height), xRadius: k, yRadius: k).fill()
                x += 18 * k
            }
        }
        let identity = nameBlock(24, ink, family: "Futura", spacing: 0.08, uppercase: true, maxWidth: 360)
            + jobBlock(10.5, accent, spacing: 0.2, uppercase: true, style: "margin:5px 0 8px") + list(ink)
        let row = table(cell(photo(92, ring: accent), "padding-right:18px;vertical-align:middle") + cell(identity), style: "margin:11px 0")
        let code = "<div style=\"font-family:'Courier New',monospace;font-size:10px;color:\(accent)\">&#9654; 00:12:06:24 &nbsp; 24 fps &nbsp; REEL 01</div>"
        let foot = table(cell(code) + "<td align=\"right\">\(dots())</td>", width: 512)
        return wrap(table(cell(holes + row + foot + "<div style=\"margin-top:6px\">\(holes)</div>", "padding:\(9 + air)px 14px"), width: 540, style: "background:\(paper)"))
    }

    private mutating func viseur() -> String {
        let me = self
        var frame = ""
        if let made = photoImage(110), let picture = NSImage(data: made.png) {
            let width = made.width + 16, height = made.height + 16
            frame = moving("viseur", width, height, alt: profile.name, element: .photo, delays: [0.5, 0.5, 0.5], plays: 3) { bounds, k, step in
                me.ns(me.paper).setFill()
                bounds.fill()
                picture.draw(in: bounds.insetBy(dx: 8 * k, dy: 8 * k))
                me.ns(me.ink).setFill()
                let long = 18 * k, thick = 2 * k
                for left in [true, false] {
                    for top in [true, false] {
                        NSRect(x: left ? 0 : bounds.width - long, y: top ? bounds.height - thick : 0, width: long, height: thick).fill()
                        NSRect(x: left ? 0 : bounds.width - thick, y: top ? bounds.height - long : 0, width: thick, height: long).fill()
                    }
                }
                guard step != 1 else { return }
                let badge = NSRect(x: 14 * k, y: bounds.height - 28 * k, width: 38 * k, height: 14 * k)
                me.ns(me.accent).setFill()
                badge.fill()
                NSAttributedString(string: "● REC", attributes: [.font: NSFont.boldSystemFont(ofSize: 8.5 * k), .foregroundColor: NSColor.white])
                    .draw(at: NSPoint(x: badge.minX + 4 * k, y: badge.minY + 2 * k))
            }
        }
        let settings = "<div style=\"font-family:'Courier New',monospace;font-size:10px;color:\(Self.muted);border-top:1px solid #dddddd;margin-top:8px;padding-top:6px\">f/2.8 &nbsp; 1/50 &nbsp; ISO 400 &nbsp; 35 mm</div>"
        let identity = nameBlock(25, ink, maxWidth: 280) + jobBlock(11, accent, style: "margin:5px 0 7px") + list(ink, labels: false) + settings
        let cells = cell(frame, "width:1%;padding-right:22px;vertical-align:middle") + cell(identity) + "<td align=\"right\" style=\"vertical-align:middle\">\(dots(true, fill: ink))</td>"
        return wrap(sheet(table(cells, width: 520), style: "padding:8px"))
    }

    private mutating func billet() -> String {
        let mono = "font-family:'Courier New',Courier,monospace;"
        let head = table(cell(photo(82), "padding-right:14px;vertical-align:middle")
            + cell(nameBlock(22, ink, family: "American Typewriter", maxWidth: 270)
                + jobBlock(10.5, accent, css: "font-weight:bold;", spacing: 0.08, uppercase: true, style: "margin-top:4px")))
        let main = small(profile.company, color: Self.muted, size: 8.5, style: "margin-bottom:8px") + head
            + "<div style=\"margin-top:10px\">\(list(ink, size: 11, font: mono))</div>"
        let bars = art("code", 90, 38) { bounds, k in
            NSColor.white.setFill()
            var x: CGFloat = 0, i = 0
            let widths: [CGFloat] = [2, 1, 3, 1, 1, 2]
            while x < bounds.width {
                let w = widths[i % widths.count] * k
                NSRect(x: x, y: 0, width: w, height: bounds.height).fill()
                x += w + 2 * k
                i += 1
            }
        }
        let stub = "<div style=\"font-family:'American Typewriter',Georgia,serif;font-size:30px;font-weight:bold;color:#ffffff\">\(Self.escape(initials))</div>"
            + "<div style=\"margin:12px 0\">\(bars)</div>\(dots(fill: "#ffffff", glyph: accent))"
        let cells = cell(main, "padding:\(14 + air)px 16px;vertical-align:top")
            + "<td width=\"122\" align=\"center\" style=\"background:\(accent);padding:\(14 + air)px 10px;border-left:2px dashed \(paper);vertical-align:middle\">\(stub)</td>"
        return wrap(table(cells, width: 540, style: "background:\(paper);border-radius:12px"))
    }

    private mutating func clap() -> String {
        let me = self
        // Animée, la claquette a besoin d'un peu d'air au-dessus pour s'ouvrir.
        let air = recipe.isAnimated ? 30 : 0
        let angles: [CGFloat] = [0, 1.6, 3.1, 3.1, 1.6, 0]
        let stripes = moving("clap", 540, 20 + air, delays: [0.8, 0.1, 0.1, 0.8, 0.07, 1]) { bounds, k, step in
            NSColor.white.setFill()
            bounds.fill()
            let bar = NSRect(x: 0, y: 0, width: bounds.width, height: 20 * k)
            NSGraphicsContext.saveGraphicsState()
            let turn = NSAffineTransform()
            turn.rotate(byDegrees: angles[step])
            turn.concat()
            me.ns(me.paper).setFill()
            bar.fill()
            me.ns(me.ink).setFill()
            var x = -bar.height
            while x < bar.width {
                let path = NSBezierPath()
                path.move(to: NSPoint(x: x, y: 0))
                path.line(to: NSPoint(x: x + 30 * k, y: 0))
                path.line(to: NSPoint(x: x + 30 * k + bar.height * 0.47, y: bar.height))
                path.line(to: NSPoint(x: x + bar.height * 0.47, y: bar.height))
                path.close()
                path.fill()
                x += 60 * k
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        let identity = nameBlock(28, ink, family: "Avenir Next Condensed", uppercase: true, maxWidth: 300) + jobBlock(11, accent, style: "margin-top:3px")
        let top = table(cell(photo(78), "width:1%;padding-right:18px;vertical-align:middle") + cell(identity) + "<td align=\"right\" style=\"vertical-align:middle\">\(dots())</td>", width: 508)
        let box = { (label: String, value: String) in
            "<td width=\"33%\" style=\"border:1px solid \(Self.muted);padding:3px 8px\">\(me.small(label, color: Self.muted, size: 8))"
                + "<div style=\"font-family:'Marker Felt','Comic Sans MS',sans-serif;font-size:12px;color:\(me.ink)\">\(Self.escape(value))</div></td>"
        }
        let slate = table(box("Prod.", profile.company) + box("Roll", "A 001") + box("Take", "01"), width: 508)
        let content = "<div style=\"padding:\(12 + air)px 16px 8px\">\(top)</div><div style=\"padding:0 16px\">\(slate)</div><div style=\"padding:9px 16px \(14 + air)px\">\(duo(ink))</div>"
        let card = table(cell(content, "padding:0"), width: 540, style: "background:\(paper);border-radius:0 0 10px 10px")
        return wrap(stripes + card)
    }

    private mutating func planche() -> String {
        let me = self
        var strip = ""
        if let source = assets.photo, let made = photoImage(74) {
            var mono = crop, close = crop
            mono.monochrome = true
            close.zoom = min(4, crop.zoom * 1.5)
            let others = [mono, close].compactMap {
                SignatureImages.photo(source, crop: $0, width: made.width, height: made.height, ringColor: accent).flatMap(NSImage.init(data:))
            }
            let shots = [NSImage(data: made.png)].compactMap { $0 } + others
            let width = shots.count * (made.width + 6) + 10, height = made.height + 16
            let turns = Array(0..<shots.count) + [0]
            strip = moving("planche", width, height, alt: profile.name, element: .photo, delays: Array(repeating: 1, count: turns.count), plays: 2) { bounds, k, step in
                me.ns("#141414").setFill()
                bounds.fill()
                for (i, shot) in shots.enumerated() {
                    shot.draw(in: NSRect(x: (8 + CGFloat(i) * CGFloat(made.width + 6)) * k, y: 8 * k, width: CGFloat(made.width) * k, height: CGFloat(made.height) * k))
                }
                // Cercle tracé au crayon gras autour d’un cliché.
                let ring = NSBezierPath(roundedRect: NSRect(x: (3 + CGFloat(turns[step] * (made.width + 6))) * k, y: 3 * k, width: CGFloat(made.width + 10) * k, height: CGFloat(made.height + 10) * k),
                                        xRadius: 26 * k, yRadius: 14 * k)
                ring.lineWidth = 2 * k
                me.ns(me.accent).setStroke()
                ring.stroke()
            }
        }
        let identity = nameBlock(23, ink) + jobBlock(11, accent, style: "margin:4px 0 7px") + duo(ink)
        let row = table(cell(identity, "vertical-align:bottom") + "<td align=\"right\" style=\"vertical-align:bottom\">\(dots(fill: ink))</td>", width: 520, style: "margin-top:10px")
        return wrap(sheet(strip + row, style: "padding:8px"))
    }

    private mutating func instantane() -> String {
        let me = self
        var print = ""
        if let made = photoImage(100), let picture = NSImage(data: made.png) {
            let cardW = CGFloat(made.width + 14), cardH = CGFloat(made.height + 30)
            let width = Int(cardW) + 26, height = Int(cardH) + 26
            let caption = profile.company
            print = art("polaroid", width, height, alt: profile.name, element: .photo) { bounds, k in
                guard let context = NSGraphicsContext.current?.cgContext else { return }
                context.translateBy(x: bounds.midX, y: bounds.midY)
                context.rotate(by: 0.087)
                let card = NSRect(x: -cardW * k / 2, y: -cardH * k / 2, width: cardW * k, height: cardH * k)
                context.setShadow(offset: CGSize(width: 0, height: -4 * k), blur: 10 * k, color: NSColor.black.withAlphaComponent(0.2).cgColor)
                NSColor.white.setFill()
                card.fill()
                context.setShadow(offset: .zero, blur: 0, color: nil)
                picture.draw(in: NSRect(x: card.minX + 7 * k, y: card.minY + 23 * k, width: CGFloat(made.width) * k, height: CGFloat(made.height) * k))
                let text = NSAttributedString(string: caption, attributes: [
                    .font: NSFont(name: "Bradley Hand", size: 12 * k) ?? .systemFont(ofSize: 12 * k), .foregroundColor: me.ns("#333333"),
                ])
                text.draw(at: NSPoint(x: -text.size().width / 2, y: card.minY + 4 * k))
                me.ns("#e8dca8").withAlphaComponent(0.7).setFill()
                NSRect(x: -22 * k, y: card.maxY - 6 * k, width: 44 * k, height: 15 * k).fill()
            }
        }
        let identity = nameBlock(30, ink, family: "Bradley Hand", maxWidth: 320) + jobBlock(11, accent, css: "font-weight:bold;", style: "margin:2px 0 8px")
            + list(ink, labels: false) + "<div style=\"margin-top:9px\">\(dots(glyph: "#ffffff"))</div>"
        return wrap(sheet(table(cell(print, "padding-right:20px;vertical-align:middle") + cell(identity)), style: "padding:8px"))
    }

    private mutating func formes() -> String {
        let me = self
        var shape = ""
        if let made = photoImage(104), let picture = NSImage(data: made.png) {
            let width = made.width + 38, height = made.height + 8
            shape = art("formes", width, height, alt: profile.name, element: .photo) { bounds, k in
                me.ns("#f4b400").setFill()
                NSBezierPath(ovalIn: NSRect(x: 0, y: bounds.height - 62 * k, width: 62 * k, height: 62 * k)).fill()
                picture.draw(in: NSRect(x: 20 * k, y: 0, width: CGFloat(made.width) * k, height: CGFloat(made.height) * k))
                let triangle = NSBezierPath()
                triangle.move(to: NSPoint(x: bounds.width - 60 * k, y: 0))
                triangle.line(to: NSPoint(x: bounds.width, y: 0))
                triangle.line(to: NSPoint(x: bounds.width - 30 * k, y: 52 * k))
                triangle.close()
                me.ns("#e63946").setFill()
                triangle.fill()
            }
        }
        let identity = nameBlock(27, ink, family: "Futura", maxWidth: 270) + jobBlock(11, accent, css: "font-weight:bold;", style: "margin:4px 0 8px")
            + list(ink, labels: false)
        let cells = cell(shape, "width:1%;vertical-align:bottom;padding:\(16 + air)px 16px 0 14px") + cell(identity, "vertical-align:bottom;padding:\(14 + air)px 0 \(14 + air)px")
            + "<td align=\"right\" style=\"vertical-align:bottom;padding:0 18px 16px 0\">\(dots(true))</td>"
        return wrap(table(cells, width: 540, style: "background:\(paper);border-radius:10px"))
    }

    private mutating func console() -> String {
        let me = self
        let mono = "font-family:Menlo,'Courier New',monospace;"
        let lights = art("dots", 34, 8) { _, k in
            for (i, hex) in ["#ff5f57", "#febc2e", "#28c840"].enumerated() {
                me.ns(hex).setFill()
                NSBezierPath(ovalIn: NSRect(x: CGFloat(i) * 13 * k, y: 0, width: 8 * k, height: 8 * k)).fill()
            }
        }
        let identity = "<div style=\"\(mono)font-size:11px;color:\(accent)\">$ whoami</div>"
            + nameBlock(20, ink, css: mono + "font-weight:bold;") + jobBlock(11, accent, css: mono, style: "margin:3px 0 8px")
            + list(ink, size: 10.5, font: mono)
        let row = table(cell(photo(86), "padding-right:18px;vertical-align:top") + cell(identity, "vertical-align:top"))
        let content = "<div style=\"padding:6px 10px;background:#1b2633\">\(lights)</div><div style=\"padding:\(12 + air)px 16px \(14 + air)px\">\(row)</div>"
        return wrap(table(cell(content, "padding:0"), width: 540, style: "background:\(paper);border-radius:10px"))
    }
}
