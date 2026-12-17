import SwiftUI
import MAiLSCore

/// Nom d'un nouveau dossier : une ligne, créé sur le serveur à la validation.
struct NewFolderSheet: View {
    @Environment(AppModel.self) private var model
    let request: FolderCreation
    @State private var name: String
    @FocusState private var focused: Bool

    init(request: FolderCreation) {
        self.request = request
        _name = State(initialValue: request.initialName)
    }

    private var issue: String? { AppModel.folderNameIssue(name, delimiter: request.delimiter) }
    private var valid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && issue == nil }

    var body: some View {
        ZStack {
            Theme.scrim.contentShape(Rectangle()).onTapGesture { model.folderCreation = nil }
            VStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64).padding(.bottom, 6).accessibilityHidden(true)
                Text(request.renaming.map { L("folder.rename.title", $0.displayPath) } ?? request.parentName.map { L("folder.new.title.inside", $0) } ?? L("folder.new.title")).font(Theme.font(16, .bold))
                    .foregroundStyle(Theme.textStrong).multilineTextAlignment(.center)
                TextField("", text: $name, prompt: Text(L("folder.new.prompt")))
                    .textFieldStyle(.plain).font(Theme.font(13)).foregroundStyle(Theme.textStrong)
                    .focused($focused)
                    .padding(.horizontal, 12).frame(height: 36)
                    .rounded(Theme.field, radius: Theme.R.row)
                    .accessibilityLabel(L("folder.new.prompt"))
                    .onSubmit { if valid { model.createFolder(named: name) } }
                    .onKeyPress(.escape) { model.folderCreation = nil; return .handled }
                    .padding(.top, 6)
                Text(issue ?? " ").font(Theme.font(11.5)).foregroundStyle(Theme.textMuted).frame(height: 14)
                HStack(spacing: 8) {
                    Button(L("remove.cancel")) { model.folderCreation = nil }.buttonStyle(FlatButtonStyle()).keyboardShortcut(.cancelAction)
                    Button(request.renaming == nil ? L("folder.new.create") : L("folder.rename.confirm")) { model.createFolder(named: name) }
                        .buttonStyle(FlatButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction).disabled(!valid)
                }
                .padding(.top, 6)
            }
            .padding(24)
            .frame(width: 340)
            .floatingSurface()
        }
        .accessibilityAddTraits(.isModal)
        .task { focused = true }
    }
}
