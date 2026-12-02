import Foundation

/// Pré-apprentissage : lire les en-têtes des messages déjà rangés, pour ne pas partir de zéro.
extension AccountSession {
    /// Les dossiers déjà sur ce Mac sont lus localement ; les autres sont ouverts en lecture seule (`EXAMINE`)
    /// sur une connexion à part, sans rien enregistrer d'autre que les caractéristiques d'en-têtes.
    /// `progress` reçoit (dossiers traités, dossiers à lire). Annulable entre deux dossiers.
    public nonisolated func prelearn(
        folders: [FolderSummary], store: MailStore, secrets: any SecretStore, perFolder: Int = 200,
        progress: @escaping @Sendable (Int, Int) -> Void
    ) async throws {
        var remote: [FolderSummary] = []
        var done = 0
        progress(0, folders.count)
        for folder in folders {
            try Task.checkCancellation()
            let local = try await store.localSamples(folderID: folder.id, limit: perFolder)
            if local.isEmpty {
                if folder.countsKnown, folder.messageCount == 0 {
                    done += 1
                    progress(done, folders.count)
                } else {
                    remote.append(folder)
                }
            } else {
                try await store.learn(folder: folder.path, accountID: accountID, samples: local)
                done += 1
                progress(done, folders.count)
            }
        }
        guard !remote.isEmpty else { return }
        guard let password = try secrets.password(for: config.secretKey), !password.isEmpty else { throw MoteurError.offline }
        let start = done
        try await IMAPSession.withSession(endpoint: config.endpoint) { session in
            try await session.login(username: config.username, password: password)
            for (index, folder) in remote.enumerated() {
                try Task.checkCancellation()
                do {
                    let status = try await session.examine(folder.path)
                    if status.exists > 0 {
                        let uids = try await session.fetchAllFlags().keys.sorted()
                        if let last = uids.last {
                            let first = uids[max(0, uids.count - perFolder)]
                            let samples = try await session.fetchHeaders(uids: first...last).map { SortSample(HeaderParser.parse($0.headerBytes)) }
                            try await store.learn(folder: folder.path, accountID: accountID, samples: samples)
                        }
                    }
                } catch MoteurError.commandFailed {
                    // Un dossier refusé par le serveur n'arrête pas les autres.
                }
                progress(start + index + 1, folders.count)
            }
        }
    }
}
