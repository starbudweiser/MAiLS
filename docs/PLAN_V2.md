# Plan validé le 03/12/2026

Maquettes : `maquettes/envoi_comptes.html` et `maquettes/idees.html` (copie conforme ; les écrans détaillés de `idees.html`
restent à préciser avant chaque lot). Tout se code dans `MAiLSCore` d'abord, avec tests, puis l'interface (4 langues).
Les envois s'essaient sur un serveur local, jamais vers une vraie adresse sans l'accord de Stéphan.

| Lot | Contenu | Points à régler |
|---|---|---|
| 1 | Écrire, répondre, transférer ; MIME (pièces jointes, signature) ; envoi SMTP (TLS 465, STARTTLS 587) ; brouillons ; ajout aux Envoyés | iCloud : mot de passe d'application ; ne jamais envoyer en clair |
| 2 | Délai d'annulation (aucun, 10, 20, 30 s), envois programmés, boîte d'envoi | Rien ne part en double après un plantage ; programmé : confirmation si l'heure est passée |
| 3 | Plusieurs comptes : préréglages, IMAP manuel, boîte commune | Outlook plus tard (OAuth, inscription chez Microsoft) |
| 4 | Conversations (A) | En-têtes Message-ID, In-Reply-To, References à stocker |
| 5 | Palette ⌘K, reporter, suivi (B, C) | Raccourcis du PRD |
| 6 | Désabonnement, pisteurs, notifications (D, F) | List-Unsubscribe et List-Unsubscribe-Post |
| 7 | Résumé, traduction, pièces jointes (E, G) | Modèles Apple sur le Mac ; boutons absents si indisponibles |
| 8 | Module de fond pour la pastille quand MAiLS est quittée | Réglage désactivé au départ ; vérifier qu'un greffon de tuile du Dock marche avec le bac à sable avant de promettre |

## Lot 8 : essai du 03/12/2026

- Un greffon de tuile (`NSDockTilePlugIn`) se charge avec une appli en bac à sable signée Developer ID, installée dans
  `~/Applications` (disque interne). Depuis un dossier du disque externe, le Dock le refuse (« not being trusted for binding »).
- Un processus en bac à sable peut lui envoyer le nombre par `DistributedNotificationCenter` (chaîne dans `object`).
- Essai fait appli lancée ; l'affichage sur l'icône d'une appli quittée reste à voir avec MAiLS gardée dans le Dock.
- Essai fait sur un Mac où l'évaluation Gatekeeper est désactivée : à revoir avec la version notarisée.
- Prévu : le même exécutable lancé sans interface par un agent `SMAppService`, qui ne lit que `STATUS` (non lus).

## Audit du 03/12/2026 (sécurité, CPU, mémoire)

Corrigé : date d'en-tête qui arrêtait l'appli, liens jamais fermés, vérification de la mise à jour, mots codés et en-têtes
démesurés, multipart géant, feuilles de style du message dans le PDF, désabonnement vers le réseau local, types
exécutables ; rafales de rafraîchissement, compteurs inchangés, minuterie de la boîte d'envoi, index (migrations v13 et
cache v2).

Restent : STARTTLS (TLS ajouté après coup, `SMTPClient.swift`) ; liste regroupée qui relit tout le dossier à chaque
rechargement ; relecture du dossier Envoyés à chaque filtrage ; resynchro de tous les drapeaux à chaque changement IDLE ;
Trousseau « data protection » ; port et clé de l'agent.

## Trois modes (03/12/2026, maquette `maquettes/modes.html`)

Fait, publié dans la 0.1.12 : Flux, Personnes, Tableau, activables dans Réglages › Modes (désactivés à l'installation).
`MAiLSCore/Modes/ModeRules.swift`, `Store/MailStore+Modes.swift` (migration v14), `App/{ModesState,AppModel+Modes}.swift`,
`UI/Modes/`.

Écarts avec la maquette : étiquettes « Avant vendredi » et bloc « À faire » non faits (il faudrait deviner des échéances
dans le texte) ; note du Flux « Échap » au lieu de « ⌘L » ; lien « Voir dans la liste » ajouté sur la carte, le volet et
les messages longs ; sélecteur absent quand la barre latérale de la liste est masquée (menu et ⌘1 à ⌘4 restent).
Essayé sur Dovecot et le faux serveur SMTP seulement. Pas essayés : glisser une carte, réponse depuis Personnes,
« Plus tard » et « Archiver » d'une personne, thème clair, plusieurs comptes.

## Batterie de tests avant la 1.0.0 (03/12/2026)

Automatique : `LocalizationTests` (mêmes clés et mêmes formats dans les 4 langues, clés du code présentes) et toute la
suite avec Dovecot. Relecture des textes des 4 langues. Parcours à l'écran en anglais, italien et espagnol, thème
sable compris, sur messages fictifs.

Corrigé : plantage de Personnes au changement de personne (présent dans la 0.1.12), sélection qui sautait après
« Archiver », erreurs du moteur restées en français, singuliers, textes faux ou mal traduits, statut de synchro coupé,
libellé « De » coupé hors français.

Pas essayable en arrière-plan ou sans vrai compte : glisser une carte, envoi réel, autres fournisseurs, alertes,
traduction aboutie, pastille MAiLS quittée, enregistrement de pièce jointe, impression, client par défaut.

## Suppression définitive (03/12/2026, demandée après la 1.0.0)

Dans la Corbeille et les Indésirables seulement : ⌫, menu Message et clic droit « Supprimer définitivement… », « Vider
la corbeille… » (menu Message, clic droit sur le dossier), toujours confirmé. `MailAction.delete` refuse tout autre
dossier ; `UID EXPUNGE` des seuls UID visés (serveur sans UIDPLUS : refus). Vider efface les messages connus de MAiLS.
Essayé sur Dovecot ; jamais sur un compte réel. Le clic droit sur le dossier n'a pas été ouvert pendant les essais.
