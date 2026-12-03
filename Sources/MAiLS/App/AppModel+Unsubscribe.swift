import AppKit
import MAiLSCore

/// Désabonnement (maquette `maquettes/desabo.html`). Rien ne part sans confirmation.
extension AppModel {
    /// Où en est la demande pour l'expéditeur du message ouvert.
    enum UnsubscribeState: Equatable {
        case sending
        case failed(String)
    }

    struct UnsubscribeRequest: Equatable {
        let sender: String
        let name: String
        let url: URL
    }

    private static var devLoopback: Bool { Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true }

    private var announcedUnsubscribe: Unsubscribe.Method? {
        guard let detail = filterDetail else { return nil }
        return Unsubscribe.method(target: detail.unsubscribeURL, oneClick: detail.unsubscribeOneClick, loopback: Self.devLoopback)
    }

    /// Jamais sur un message suspect ni dans les indésirables : y répondre signalerait que l'adresse est lue.
    var unsubscribeRefused: Bool { announcedUnsubscribe != nil && (isSuspectOpen || messageFolder?.role == "junk") }

    var unsubscribeMethod: Unsubscribe.Method? {
        let role = messageFolder?.role
        guard !unsubscribeRefused, role != "sent", role != "drafts" else { return nil }
        return announcedUnsubscribe
    }

    private var unsubscribeSender: String? { selectedMessage?.fromEmail?.lowercased() }
    var unsubscribeState: UnsubscribeState? { unsubscribeSender.flatMap { unsubscribeStates[$0] } }

    var canUnsubscribe: Bool {
        !showSignatures && !compose.isOpen && confirmingUnsubscribe == nil && unsubscribeMethod != nil && unsubscribedDate == nil && unsubscribeState != .sending
    }

    /// Bouton, menu ou touche U.
    func unsubscribe() {
        guard canUnsubscribe, let method = unsubscribeMethod else { return }
        switch method {
        case .oneClick(let url):
            guard let sender = unsubscribeSender else { return }
            confirmingUnsubscribe = UnsubscribeRequest(sender: sender, name: selectedMessage?.fromName ?? sender, url: url)
        case .page(let url):
            NSWorkspace.shared.open(url)
        case .mail(let link):
            writeMessage(to: link.to.joined(separator: ", "), subject: link.subject.isEmpty ? "unsubscribe" : link.subject, body: link.body)
        }
    }

    func confirmUnsubscribe() {
        guard let request = confirmingUnsubscribe else { return }
        confirmingUnsubscribe = nil
        unsubscribeStates[request.sender] = .sending
        Task {
            do {
                try await Unsubscribe.post(request.url)
                try? await store.recordUnsubscribed(sender: request.sender)
                unsubscribeStates[request.sender] = nil
                if unsubscribeSender == request.sender { unsubscribedDate = Date() }
            } catch Unsubscribe.Failure.status(let code) {
                unsubscribeStates[request.sender] = .failed(L("unsub.error.status", code))
            } catch Unsubscribe.Failure.network(let detail) {
                unsubscribeStates[request.sender] = .failed(detail)
            } catch {
                unsubscribeStates[request.sender] = .failed(error.localizedDescription)
            }
        }
    }

    func reloadUnsubscribed() async {
        guard let sender = unsubscribeSender else { unsubscribedDate = nil; return }
        let date = try? await store.unsubscribedDate(sender: sender)
        if unsubscribeSender == sender { unsubscribedDate = date }
    }
}
