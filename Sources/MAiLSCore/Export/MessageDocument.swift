import Foundation

/// Le document d'un message pour l'export PDF : en-tête, corps nettoyé, liste des pièces jointes.
/// Chaque élément qu'on peut écarter porte `data-mx` (`entete`, `dest`, `signature`, `mentions`, `citation`, `pj`).
public enum MessageDocument {
    public struct Labels: Sendable {
        public var from, to, cc, attachments, noSubject: String
        public init(from: String, to: String, cc: String, attachments: String, noSubject: String) {
            self.from = from
            self.to = to
            self.cc = cc
            self.attachments = attachments
            self.noSubject = noSubject
        }
    }

    public static func html(_ message: ReadableMessage, date: String, labels: Labels) -> String {
        let h = message.headers
        let escape = HTMLSanitizer.escape
        func list(_ addresses: [MailAddress]) -> String {
            addresses.map { a in escape(a.name.map { "\($0) <\(a.email)>" } ?? a.email) }.joined(separator: ", ")
        }
        var head = "<div data-mx=\"entete\"><div class=\"mx-subject\">\(escape(h.subject.isEmpty ? labels.noSubject : h.subject))</div>"
        head += "<div class=\"mx-meta\">\(h.from.map { "\(escape(labels.from)) : \(list([$0])) · " } ?? "")\(escape(date))</div></div>"
        var recipients: [String] = []
        if !h.to.isEmpty { recipients.append("\(escape(labels.to)) : \(list(h.to))") }
        if !h.cc.isEmpty { recipients.append("\(escape(labels.cc)) : \(list(h.cc))") }
        if !recipients.isEmpty { head += "<div data-mx=\"dest\" class=\"mx-meta\">\(recipients.joined(separator: " · "))</div>" }
        head += "<hr class=\"mx-rule\">"

        var foot = ""
        if !message.attachments.isEmpty {
            let names = message.attachments.map {
                "\(escape($0.filename)) (\(ByteCountFormatter.string(fromByteCount: Int64($0.size), countStyle: .file)))"
            }
            foot = "<div data-mx=\"pj\" class=\"mx-meta\" style=\"margin-top:16px\">\(escape(labels.attachments)) : \(names.joined(separator: ", "))</div>"
        }
        let style = "<style>.mx-subject{font-size:17px;font-weight:700;margin-bottom:3px}.mx-meta{color:#666;font-size:12px}"
            + ".mx-rule{border:0;border-top:1px solid #ddd;margin:12px 0}.mx-text{white-space:pre-wrap;margin:0 0 12px}"
            + ".mx-off{opacity:.22!important;text-decoration:line-through}.mx-gone{display:none!important}</style>"

        let base = message.hasHTML ? message.originalHTML : HTMLSanitizer.wrapPlain("")
        let body = message.hasHTML ? nil : plainBody(message.readingText)
        guard let open = base.range(of: "<body>"), let close = base.range(of: "</body>", options: .backwards) else { return base }
        // Les feuilles de style du message pourraient masquer ou réécrire l'en-tête (faux expéditeur dans le PDF).
        let inner = body ?? String(base[open.upperBound..<close.lowerBound])
            .replacingOccurrences(of: "<style>[\\s\\S]*?</style>", with: "", options: .regularExpression)
        return String(base[..<open.upperBound]) + style + head + "<div class=\"mx-body\">" + inner + "</div>" + foot + String(base[close.lowerBound...])
    }

    private static let legal = "confidenti|disclaimer|intended recipient|privileged|destinataire|ne pas diffuser|confidencial|riservat"

    static func isLegal(_ paragraph: String) -> Bool {
        paragraph.count < 1200 && paragraph.range(of: legal, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Un message en texte seul, découpé en paragraphes reconnus.
    static func plainBody(_ text: String) -> String {
        var blocks: [(kind: String?, lines: [String])] = []
        var signature = false, quoted = false
        func add(_ kind: String?, _ line: String) {
            if let last = blocks.indices.last, blocks[last].kind == kind { blocks[last].lines.append(line) } else { blocks.append((kind, [line])) }
        }
        for line in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // « Le … a écrit : » ouvre la partie citée ; tout ce qui suit en fait partie.
            if trimmed.range(of: "(a écrit|wrote|escribió|ha scritto)\\s*:$", options: .regularExpression) != nil { quoted = true }
            if line == "-- " || trimmed == "--" { signature = true }
            if quoted || trimmed.hasPrefix(">") { add("citation", line) }
            else if signature { add("signature", line) }
            else { add(nil, line) }
        }
        return blocks.flatMap { block -> [String] in
            let paragraphs = block.lines.joined(separator: "\n").components(separatedBy: "\n\n")
            return paragraphs.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map { paragraph in
                let kind = block.kind ?? (isLegal(paragraph) ? "mentions" : nil)
                let mark = kind.map { " data-mx=\"\($0)\"" } ?? ""
                return "<p class=\"mx-text\"\(mark)>\(HTMLSanitizer.escape(paragraph))</p>"
            }
        }.joined()
    }

    /// Script de l'application (celui du message reste désactivé) : repère les mentions et citations du HTML,
    /// applique les choix et signale les clics.
    public static let script = """
        (() => {
          const legal = /\(legal)/i;
          const body = document.querySelector('.mx-body');
          if (body) {
            body.querySelectorAll('blockquote').forEach(e => e.setAttribute('data-mx', 'citation'));
            body.querySelectorAll('p,div,td,span,font,small').forEach(e => {
              const t = e.textContent.trim();
              if (!e.closest('[data-mx]') && !e.querySelector('p,div,table') && t.length > 40 && t.length < 1200 && legal.test(t)) e.setAttribute('data-mx', 'mentions');
            });
          }
          let off = [];
          const matches = kind => kind === 'images' ? [...document.querySelectorAll('.mx-body img')] : [...document.querySelectorAll('[data-mx="' + kind + '"]')];
          window.mxApply = (kinds, final) => {
            off = kinds;
            document.querySelectorAll('.mx-off,.mx-gone').forEach(e => e.classList.remove('mx-off', 'mx-gone'));
            kinds.forEach(k => matches(k).forEach(e => e.classList.add(final ? 'mx-gone' : 'mx-off')));
            document.querySelectorAll('[data-mx-manual]').forEach(e => e.classList.add(final ? 'mx-gone' : 'mx-off'));
          };
          document.addEventListener('click', event => {
            event.preventDefault();
            const image = event.target.closest('img');
            const marked = event.target.closest('[data-mx]');
            if (image) { window.webkit.messageHandlers.mx.postMessage('images'); return; }
            if (marked) { window.webkit.messageHandlers.mx.postMessage(marked.getAttribute('data-mx')); return; }
            const block = event.target.closest('p,li,table,div,h1,h2,h3,pre');
            if (!block || block.classList.contains('mx-body') || block === document.body) return;
            block.toggleAttribute('data-mx-manual');
            window.mxApply(off, false);
          });
          return ['entete','dest','images','signature','mentions','citation','pj'].filter(k => matches(k).length > 0);
        })()
        """
}
