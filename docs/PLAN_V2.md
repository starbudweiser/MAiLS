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
