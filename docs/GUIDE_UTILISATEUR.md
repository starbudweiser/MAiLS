# MAiLS, guide de l'utilisateur

MAiLS est un client de messagerie pour macOS 15 et plus, sur Apple Silicon. Il lit iCloud, Gmail et les autres comptes IMAP, en français, anglais, espagnol ou italien. Version 1.12.7.

## Ajouter un compte

Choisissez le service (iCloud, Gmail, Yahoo, Orange, Free, Fastmail, Infomaniak ou IMAP), puis saisissez l'adresse et le mot de passe. Beaucoup de services demandent un mot de passe d'application, à créer chez eux : la fiche explique lequel. Il est rangé dans le Trousseau de macOS, et seules les connexions chiffrées sont acceptées.

Pour Gmail, la fiche propose aussi la page de connexion de Google. Cette inscription est encore en mode test chez Google : sauf si votre adresse fait partie des testeurs, prenez le mot de passe d'application. Outlook et Hotmail ne sont pas encore pris en charge.

D'autres comptes s'ajoutent par le menu Compte. À partir de deux, la barre latérale montre une Réception et des Envoyés communs, et une bande de couleur indique le compte de chaque message.

## Lire

La fenêtre réunit les dossiers, la liste des messages et le message ouvert. Un message s'affiche en texte (Lecture) ou avec sa mise en page (Original). La vue Original s'ouvre sans JavaScript et ne charge rien depuis le réseau. Les images distantes restent bloquées tant que vous n'avez pas cliqué sur leur pastille.

- Les réponses sont regroupées en une conversation (désactivable dans les Réglages).
- « Aller à un dossier » (⌘J) retrouve un dossier dans un grand arbre. Vous pouvez épingler des dossiers, en créer (⌥⌘N) et les renommer.
- La recherche (⌘F) accepte `from:`, `to:` et `is:unread`.
- Quick Look prévisualise les pièces jointes, que vous pouvez enregistrer une par une ou toutes ensemble. Les programmes et les scripts n'ont pas d'aperçu.
- Le résumé demande Apple Intelligence. La traduction utilise celle de macOS, et rien ne quitte le Mac.
- La disposition verticale (⌥⌘O) place la liste au-dessus du message.

## Ranger

| Action | Touches |
| --- | --- |
| Archiver | `E` ou `⌃⌘A` |
| Mettre à la corbeille | `⌫` ou `#` |
| Lu ou non lu | `M` ou `⇧⌘U` |
| Annuler | `Z` ou `⌘Z` |
| Indésirables | `⇧⌘J` |
| Déplacer dans un dossier | `⇧⌘M` |
| Message suivant ou précédent | `J` / `K` |

Un déplacement attend 8 secondes avant de partir vers le serveur. La suppression définitive n'existe que dans la Corbeille et les Indésirables, avec confirmation.

Un clic droit sur un message propose jusqu'à trois dossiers, d'après vos rangements précédents. Rien n'est déplacé sans vous.

### Étiquettes

`F` puis un chiffre pose une étiquette (À répondre, À payer, En attente, À lire, Important, Perso, Un jour). `⇧F` fixe une échéance et `⌥F` marque comme fait. Ce sont des drapeaux de couleur d'Apple Mail, visibles aussi sur l'iPhone. La section « À traiter » de la barre les rassemble.

### Plus tard

`H` reporte un message à ce soir (18 h), demain matin, lundi ou une autre date. Vous pouvez aussi demander un rappel à 2 ou 7 jours si personne ne répond. Tout reste sur votre Mac, et MAiLS doit être ouverte.

## Écrire et envoyer

`⌘N` ou `C` ouvre un message, `⌘R` répond, `⇧⌘R` répond à tous et `⇧⌘F` transfère. La mise en page (police, couleurs, listes, liens, alignement) se règle dans la barre du panneau, et une image peut se placer dans le texte.

- `⇧⌘P` montre le message comme le recevra le destinataire.
- `⌘S` range le brouillon dans le dossier Brouillons du compte.
- `⇧⌘D` envoie. Vous pouvez annuler pendant 10, 20 ou 30 secondes selon le réglage, ou programmer l'envoi.
- Les messages en attente sont dans la boîte d'envoi. Un envoi programmé ne part que si MAiLS est ouverte.

### Signatures

`⇧⌘G` ouvre l'atelier : modèles Classic (14) et Design (12), avec photo, logo, réseaux et bannière. Les images voyagent avec la signature. « Exporter » donne la marche à suivre pour Apple Mail, Gmail, Outlook, Thunderbird, iPhone et iPad, ou enregistre des fichiers.

## Se protéger

MAiLS signale les messages qui ressemblent à du hameçonnage, donne les raisons et désactive leurs liens. Il repère aussi les publicités et les lettres d'information. Au départ, il se contente de signaler. Seuls les expéditeurs bloqués (`⇧⌘B`) sont déplacés, et un rangement automatique s'active dans les Réglages.

Les images de suivi ne sont jamais chargées. Aucun filtre n'attrape tout : un message sans avertissement n'est pas forcément sûr.

Quand une lettre d'information annonce le désabonnement en un clic, `U` le propose et demande confirmation.

## Trois modes

Dans Réglages › Modes, désactivés au départ :

- Flux : un message non lu à la fois, à archiver, reporter, répondre ou jeter.
- Personnes : tous vos échanges avec un correspondant.
- Tableau : des colonnes À répondre, À lire, En attente et Fait.

`⌘1` à `⌘4` changent de mode, Échap revient à la liste. `⌘K` ouvre la palette de commandes.

## Accès pour un agent IA

Désactivé au départ (Réglages › Agent). Le serveur MCP écoute sur ce Mac seulement, avec une clé, quand MAiLS est ouverte. Vous choisissez les dossiers visibles. Le message sélectionné et ceux que vous partagez par clic droit restent lisibles quel que soit leur dossier. L'agent ne peut ni envoyer ni supprimer définitivement. Un e-mail peut contenir un texte écrit pour piloter un agent, et un agent hébergé en ligne reçoit les messages qu'il lit.

## Réglages utiles

Apparence, couleurs, notifications (désactivées au départ), pastille des non lus quand MAiLS est quittée, et recherche des mises à jour une fois par jour. Pour les liens `mailto:`, macOS réserve le choix du logiciel par défaut à Mail : Mail › Réglages › Général.

## Licence et soutien

Licence MIT, © 2026 Starbudweiser. Fourni tel quel, sans garantie. Pour soutenir le projet : https://github.com/sponsors/starbudweiser
