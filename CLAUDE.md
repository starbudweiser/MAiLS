# CLAUDE.md — Instructions d'architecture et de développement pour MAiLS

Tu es un ingénieur logiciel senior macOS (Swift 6, SwiftUI, AppKit, GRDB, SwiftNIO).
Ce dépôt contient les spécifications et la base du projet **MAiLS**, un client de messagerie natif macOS ultra-rapide, 100 % Flat et orienté productivité clavier.

## 1. Documentation de référence obligatoire
Avant d'écrire la moindre ligne de code, lis et applique strictement :
- `docs/PRD.md` : Périmètre fonctionnel, raccourcis clavier, fonctionnalités avancées (Snooze, Follow-up, Anti-tracker, Désabonnement 1 clic, Palette `Cmd+K`).
- `docs/DESIGN_SYSTEM.md` : MAiLS suit **Socle** (décision du 14/11/2026) : règles, traduction pour un client mail, points à décider. Ancien thème AppTheme archivé dans `docs/archive/`.
- `docs/MOTEUR_IMAP_RESULTATS.md` : moteur IMAP/FTS5 déjà essayé (lecture seule, sur Dovecot) ; son code est dans `Sources/MAiLSCore/` (modules `Mail`, `IMAP`, `Store`).
- `docs/ARCHITECTURE.md` : Schéma SQLite/GRDB + FTS5, moteurs IMAP/SMTP, sécurité Keychain et structure des dossiers.

## 2. Règles strictes d'implémentation
1. **Esthétique : Flat Round de Socle, arrondis « Doux » (8 px)** (décision du 01/12/2026) :
   - **INTERDICTION ABSOLUE** de `.ultraThinMaterial`, `.regularMaterial`, `NSVisualEffectView`, flous et dégradés. Ombre seulement pour les surfaces flottantes (feuille, confirmation).
   - Couleurs, rayons et textes dans `Sources/MAiLS/UI/Theme.swift` ; composants dans `UI/Components/Flat.swift`. Aucune valeur hexadécimale dans les vues.
   - La maquette validée `maquettes/detail.html` fait loi (voir `docs/DESIGN_SYSTEM.md`) : tout écart ou nouvel écran se maquette et se valide avant d'être codé.
   - Le nom s'écrit « MAiLS » avec le « i » dans la couleur du logo (`Text(branded:)`), sauf dans les menus, titres de fenêtre et notifications.
2. **Performance & Concurrence (Swift 6) :**
   - Respecter la concurrence stricte Swift 6 (`Sendable`, acteurs isolés pour le réseau et la base de données).
   - La liste centrale des e-mails doit utiliser un wrapper AppKit `NSTableView` (`NSViewRepresentable`) pour garantir un défilement à 120 Hz sur plus de 100 000 messages.
   - Le rendu des e-mails HTML utilise `WKWebView` avec JavaScript désactivé (`allowsContentJavaScript = false`) et filtrage des pixels de suivi `1x1`.
3. **Qualité & Fiabilité :**
   - Stockage exclusif des mots de passe et jetons dans le trousseau macOS (`Security.framework`), jamais dans `UserDefaults` ni SQLite.
   - Écriture atomique et gestion explicite des erreurs réseau/IMAP/SMTP (jamais de `try!` ni de force unwrap `!` en production).
   - Écrire des tests unitaires (`swift test`) pour les parsers MIME/IMAP, les requêtes FTS5 GRDB et le moteur de règles anti-tracker.

## 3. État et suite (architecture validée le 14/11/2026, voir `docs/ARCHITECTURE.md`)
Paquet : `MAiLSCore` (logique, sans interface) ← `MAiLS` (application) ; `mails-bench` (outil d'essai) ; tests dans `Tests/MAiLSCoreTests` (144 tests ; ceux de Dovecot : `Fixtures/dovecot/start_dovecot.sh start` puis `MOTEUR_DOVECOT_PORT=14500 swift test`).
**V0 (lecture seule, un compte iCloud) construite le 14/11/2026, essayée sur Dovecot** : Trousseau, synchro continue des 5 dossiers principaux avec IDLE et reconnexion (les autres dossiers iCloud sont listés et synchronisés au premier clic, 15/11/2026), MIME, mode lecture, original nettoyé (WebKit sans JavaScript ni contenu distant), liste `NSTableView` paginée, recherche (`from:`, `to:`, `is:unread`), 4 langues. **Validée sur le vrai compte iCloud de Stéphan le 15/11/2026** (88 tests au départ, 103 aujourd'hui). **Barre latérale des dossiers refaite le 15/11/2026** (788 dossiers sur 6 niveaux chez Stéphan) : arbre repliable (une ligne par dossier, nom du dernier niveau), « Aller à un dossier » (⌘J), dossiers épinglés, interrupteur « masquer les dossiers vides », chemin cliquable au-dessus de la liste, flèches du clavier ; compteurs de tous les dossiers lus par `STATUS` (lecture seule) ; logique pure dans `Sources/MAiLSCore/Accounts/FolderTree.swift`.
Construire et installer : `scripts/build_app.sh dev` (build/MAiLS Dev.app, identifiant `fr.stephan.mails.dev`, données à part) puis `scripts/build_app.sh local` (~/Applications/Applications Personnelles/MAiLS.app). Ne lance rien. Essais automatiques : `open -g -n "build/MAiLS Dev.app" --env MAILS_DEV_ACCOUNT=127.0.0.1:14500:test:test` (version dev seulement, boucle locale seulement) avec Dovecot démarré, puis pilotage en arrière-plan (computer-use, `app_*`).
**v0.1.0 notarisée et publiée le 15/11/2026** : dépôt privé `starbudweiser/MAiLS` (branche `main`), `./release.sh` (compile la version locale, notarise une copie avec le bac à sable conservé, release GitHub), README avec section « About ». **Icône et couleur du logo faites le 15/11/2026** (concept A, orange #FF6B2B ; `assets/MAiLS.icns`, prise par `build_app.sh`) : elle n'est pas dans la v0.1.0 mais dans la **v0.1.1, notarisée et publiée le 15/11/2026** ; la barre latérale refaite est dans la **v0.1.2 (16/11/2026)**, relue par trois tours de revue multi-agents (11 défauts corrigés, dont une régression des flèches du clavier). **v0.1.4 (27/11/2026)** : en-tête aligné sur les boutons de fenêtre, et **mise à jour automatique** (`Sources/MAiLS/App/Updater.swift`, logique pure `MAiLSCore/Updates/ReleaseInfo.swift` testée ; recherche quotidienne dans les releases du dépôt, désormais public ; l'appli étant dans le bac à sable, elle télécharge, vérifie la signature Developer ID (équipe 35KLMK53PN) et dépose la nouvelle version dans Téléchargements, sans se remplacer ; réglages ⌘, et menu « Rechercher les mises à jour… »). Reste avant une vraie diffusion : alertes centrées sur la fenêtre (`runCenteredOnAppWindow`).
**v0.1.5, notarisée et publiée le 02/12/2026** (tout ce qui suit, jusqu'aux signatures) : interface Flat Round (maquette validée), barre latérale masquable, réglage Apparence (sombre par défaut, clair sable, Auto).
**V1 actions faite le 01/12/2026** (publiée) : `E` archiver, `#`/`⌫` corbeille, `M` lu/non lu, `Z` annuler (8 s), menu « Message » et menu contextuel ; moteur dans `Store/MailStore+Actions.swift`, `IMAP/IMAPSession+Actions.swift` et `AccountSession.perform`. Essayée sur le faux serveur et sur Dovecot, **jamais sur un compte réel**. Les actions ne s'essaient qu'en local.
**Filtrage fait le 01/12/2026** (maquette `maquettes/filtrage.html`) : `Sources/MAiLSCore/Filtering/`, `Store/MailStore+Filtering.swift`, interface `UI/Filter/`. Réglage validé : signaler seulement ; seuls les expéditeurs bloqués sont déplacés. Import d'Apple Mail jamais essayé dans l'appli sur les vrais fichiers. Signatures : maquette `maquettes/signatures.html` et `docs/SIGNATURES_FILTRAGE.md` validées, à coder.
**Signatures faites le 02/12/2026** (maquette `maquettes/signatures.html`) : `Sources/MAiLSCore/Signatures/`, `Store/MailStore+Signatures.swift`, `App/SignaturesModel.swift`, `UI/Signatures/` ; menu Fenêtre › Signatures (⇧⌘G). Copie seulement, insertion à l'envoi avec la V2. Essayées dans la version dev sur des données fictives.
**v0.1.6, notarisée et publiée le 02/12/2026** : import d'Apple Mail en un clic (lecture directe de la liste de blocage, exception du bac à sable pour ce seul fichier) ; signatures publiées depuis la v0.1.5.
**v0.1.7, notarisée et publiée le 02/12/2026** : progression de l'analyse des envois, extraction des signatures corrigée (adresse, fixe, portable).
Reste : envoi SMTP (V2), palette ⌘K, snooze, suivi, désabonnement (V3). Tout nouvel écran se maquette et se valide avant d'être codé.
