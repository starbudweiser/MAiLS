import AppKit
import MAiLSCore
import SwiftUI

/// Cadrage de la photo : glisser pour déplacer, pincer ou molette pour zoomer.
struct CropSheet: View {
    @Environment(AppModel.self) private var app
    @State private var crop = PhotoCrop()
    @State private var image: CGImage?
    @State private var dragStart: CGPoint?
    @State private var zoomStart: Double?
    @State private var monitor: Any?
    @State private var overFrame = false
    private var model: SignaturesModel { app.signatures }

    private let stage: CGFloat = 420
    /// Le cadre à l'écran a exactement le rapport de la forme.
    private var mask: CGSize {
        let aspect = crop.shape.aspect
        return aspect >= 1 ? CGSize(width: aspect > 1 ? 330 : 300, height: (aspect > 1 ? 330 : 300) / aspect)
            : CGSize(width: 300 * aspect, height: 300)
    }

    private func outline(in rect: CGRect) -> Path {
        // Le contour du cœur a l'origine en bas ; SwiftUI l'a en haut.
        let flip = CGAffineTransform(translationX: 0, y: rect.minY + rect.maxY).scaledBy(x: 1, y: -1)
        return Path(SignatureImages.outline(crop.shape, in: rect).cgPath).applying(flip)
    }

    var body: some View {
        SignatureSheet(title: L("sig.crop.title"), subtitle: L("sig.crop.subtitle"), width: 820, onClose: { model.sheet = nil }) {
            HStack(alignment: .top, spacing: 20) {
                frameView
                controls
            }
            HStack(spacing: 8) {
                Button(L("sig.crop.change")) {
                    if let url = chooseSignatureFile([.image], message: L("sig.photo.panel")), let data = try? Data(contentsOf: url) {
                        model.setPhoto(data)
                        crop = model.draft?.content.crop ?? PhotoCrop()
                        reorient()
                    }
                }
                .buttonStyle(FlatButtonStyle())
                Spacer()
                Button(L("remove.cancel")) { model.sheet = nil }.buttonStyle(FlatButtonStyle()).keyboardShortcut(.cancelAction)
                Button(L("sig.crop.use")) {
                    model.draft?.content.crop = crop
                    model.sheet = nil
                }
                .buttonStyle(FlatButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction)
            }
            .padding(.top, 16)
        }
        .onAppear {
            crop = model.draft?.content.crop ?? PhotoCrop()
            reorient()
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                guard overFrame else { return event }
                zoom(to: crop.zoom * (1 + event.scrollingDeltaY / 300))
                return nil
            }
        }
        .onDisappear { if let monitor { NSEvent.removeMonitor(monitor) } }
        .onChange(of: crop.angle) { reorient() }
        .onChange(of: crop.quarterTurns) { reorient() }
        .onChange(of: crop.monochrome) { reorient() }
    }

    private func reorient() {
        guard let data = model.photoData, let source = SignatureImages.load(data, maxPixels: 1200) else { return }
        image = SignatureImages.oriented(source, crop: crop)
    }

    private func zoom(to value: Double) { crop.zoom = min(4, max(1, value)) }

    private var frameView: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            if let image {
                let rect = SignatureImages.cropRect(imageWidth: Double(image.width), imageHeight: Double(image.height), crop: crop)
                let scale = mask.width / rect.width
                Image(decorative: image, scale: 1)
                    .resizable()
                    .frame(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
                    .offset(x: (stage - mask.width) / 2 - rect.minX * scale, y: (stage - mask.height) / 2 - rect.minY * scale)
                // Voile percé de la forme choisie, et repères des tiers.
                let hole = CGRect(x: (stage - mask.width) / 2, y: (stage - mask.height) / 2, width: mask.width, height: mask.height)
                Path { path in
                    path.addRect(CGRect(x: 0, y: 0, width: stage, height: stage))
                    path.addPath(outline(in: hole))
                }
                .fill(Color.black.opacity(0.58), style: FillStyle(eoFill: true))
                Path { path in
                    for i in 1...2 {
                        let x = hole.minX + hole.width * CGFloat(i) / 3, y = hole.minY + hole.height * CGFloat(i) / 3
                        path.move(to: CGPoint(x: x, y: hole.minY)); path.addLine(to: CGPoint(x: x, y: hole.maxY))
                        path.move(to: CGPoint(x: hole.minX, y: y)); path.addLine(to: CGPoint(x: hole.maxX, y: y))
                    }
                }
                .stroke(Color.white.opacity(0.35), lineWidth: 1)
                .clipShape(outline(in: hole))
                outline(in: hole).stroke(Color.white, lineWidth: 2)
            }
            Text(L("sig.crop.hint")).font(Theme.font(11.5)).foregroundStyle(.white)
                .frame(width: stage).offset(y: stage - 28)
        }
        .frame(width: stage, height: stage)
        .clipShape(RoundedRectangle(cornerRadius: Theme.R.row, style: .continuous))
        .contentShape(Rectangle())
        .onHover { overFrame = $0 }
        .gesture(DragGesture()
            .onChanged { drag in
                guard let image else { return }
                let width = Double(image.width), height = Double(image.height)
                let rect = SignatureImages.cropRect(imageWidth: width, imageHeight: height, crop: crop)
                // On repart du centre réellement affiché, sans zone morte aux bords.
                let start = dragStart ?? CGPoint(x: rect.midX, y: rect.midY)
                dragStart = start
                let scale = mask.width / rect.width
                crop.centerX = (start.x - drag.translation.width / scale) / width
                crop.centerY = (start.y - drag.translation.height / scale) / height
            }
            .onEnded { _ in dragStart = nil })
        .simultaneousGesture(MagnifyGesture()
            .onChanged { value in
                let start = zoomStart ?? crop.zoom
                zoomStart = start
                zoom(to: start * value.magnification)
            }
            .onEnded { _ in zoomStart = nil })
        .accessibilityLabel(L("sig.crop.title"))
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("sig.crop.shape")).font(Theme.font(11, .semibold)).foregroundStyle(Theme.textMuted).padding(.bottom, 6)
            ShapeChoice(selection: crop.shape) { crop.shape = $0 }
            FieldLabel(L("sig.crop.zoom"))
            Slider(value: $crop.zoom, in: 1...4).accessibilityLabel(L("sig.crop.zoom"))
            FieldLabel(L("sig.crop.straighten"))
            Slider(value: $crop.angle, in: -15...15).accessibilityLabel(L("sig.crop.straighten"))
            HStack(spacing: 8) {
                Button(L("sig.crop.face")) {
                    if let data = model.photoData, let centered = SignatureImages.centeredOnFace(data, crop: crop) { crop = centered }
                }
                .buttonStyle(FlatButtonStyle())
                Button(L("sig.crop.rotate")) { crop.quarterTurns = (crop.quarterTurns + 1) % 4 }.buttonStyle(FlatButtonStyle())
            }
            .padding(.top, 8)
            FieldLabel(L("sig.crop.adjust"))
            toggle(L("sig.crop.mono"), $crop.monochrome)
            toggle(L("sig.crop.ring"), $crop.ring).padding(.top, 10)
            FieldLabel(L("sig.crop.realSize"))
            sizes
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func toggle(_ title: String, _ value: Binding<Bool>) -> some View {
        HStack {
            Text(title).font(Theme.font(12.5)).foregroundStyle(Theme.text)
            Spacer()
            Toggle(title, isOn: value).toggleStyle(.switch).labelsHidden()
        }
    }

    @ViewBuilder private var sizes: some View {
        let height = Int((84 / crop.shape.aspect).rounded())
        let accent = model.draft?.content.recipe.accent ?? "#12355b"
        if let data = model.photoData,
           let png = SignatureImages.photo(data, crop: crop, width: 84, height: height, ringColor: accent),
           let preview = NSImage(data: png) {
            HStack(spacing: 18) {
                ForEach([84.0, 56, 40], id: \.self) { side in
                    Image(nsImage: preview).resizable().frame(width: side, height: side / crop.shape.aspect)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .rounded(.white, radius: Theme.R.row)
            .accessibilityHidden(true)
        }
    }
}
