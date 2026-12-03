import Foundation

/// Point d'entrée : l'application, ou la passe sans interface de l'agent de la pastille.
@main
enum Entry {
    static func main() {
        guard CommandLine.arguments.contains(BackgroundBadge.argument) else { return MAiLSApp.main() }
        // Un serveur muet ne doit pas laisser le processus en vie.
        alarm(90)
        Task {
            await BackgroundBadge.runAgent()
            // Le temps que la notification parte.
            try? await Task.sleep(for: .milliseconds(500))
            exit(0)
        }
        dispatchMain()
    }
}
