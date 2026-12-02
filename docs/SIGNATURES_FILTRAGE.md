# Signatures et filtrage : architecture proposée

Maquettes et architecture validées le 01/12/2026. Filtrage codé le même jour (publicités signalées sans déplacement par défaut). Signatures codées le 02/12/2026 : Fenêtre › Signatures (⇧⌘G). Elles se copient ; l'insertion automatique viendra avec l'envoi (V2). Pas encore faits : date de fin d'une signature, cadres de repérage sur l'image d'un exemple. La page web n'est pas affichée pour désigner la signature : MAiLS propose les blocs trouvés dans une liste. Maquettes : `maquettes/signatures.html` et `maquettes/filtrage.html`.

## Signatures (`MAiLSCore/Signatures`)

| Module | Rôle |
|---|---|
| `SignatureProfile` | Informations, réseaux, photo, logo, bannière, mention |
| `StyleRecipe` | Disposition, couleurs, polices, forme de la photo, style des icônes. Les dix modèles sont des recettes. |
| `Renderer` | HTML en tableaux avec styles en ligne, version texte, images jointes au message (CID) |
| `Extractor` et importeurs | Messages envoyés, signatures d'Apple Mail, `.html`, `.eml`, `.vcf`, texte collé |
| `Learner` | Tire une recette d'un exemple |
| `PhotoEditor` | Cadrage, rotation, noir et blanc. Visage repéré avec Vision. |

**Apprentissage.** Pour du HTML (fichier, code, message reçu), MAiLS lit la structure et les styles sans exécuter de script. Pour une image ou une capture, Vision repère le texte et les visages, et les couleurs dominantes sont mesurées. Pour une page web, le téléchargement n'a lieu qu'à votre demande, en HTTPS, puis vous désignez la signature à étudier. Le résultat se limite aux blocs que MAiLS sait composer : un dessin très particulier sera approché. Les textes, photos et logos de l'exemple ne sont pas repris.

**Extraction des informations.** Détecteurs d'Apple (téléphones, adresses, liens) et règles de lecture. Le modèle de langue intégré à macOS peut compléter quand il est disponible (macOS 26 ou plus récent). Rien n'est envoyé à l'extérieur.

**Icônes.** Tracés vectoriels dans l'appli, convertis en PNG haute définition à l'export, car plusieurs messageries n'affichent pas le SVG. Pour les logos des réseaux, la bibliothèque Simple Icons est envisagée (licence à vérifier à l'intégration ; les marques restent à leurs propriétaires).

**Stockage.** Deux tables SQLite (signatures, recettes). Images dans le dossier de données de l'appli. Les originaux ne sont jamais modifiés.

## Filtrage (`MAiLSCore/Filtering`)

| Module | Rôle |
|---|---|
| `MessageSignals` | En-têtes (`Authentication-Results`, `List-Unsubscribe`, `List-ID`), liens, domaines imitateurs, pièces jointes à risque |
| `PhishingScorer` | Règles notées, chacune avec une raison affichable |
| `BulkClassifier` | En-têtes de diffusion, puis classement local entraîné par vos corrections |
| `BlockList` | Adresses et domaines bloqués, origine, action |
| `AppleBlockImport` | Liste de blocage d'Apple Mail et règles de Mail qui visent un expéditeur |

**Actions.** Déplacement vers Indésirables ou Corbeille par la file `pending_ops` déjà en place. Aucune suppression définitive. Le rangement automatique est désactivé au départ.

**Synchro.** Il faut récupérer quelques en-têtes de plus ; les messages déjà synchronisés seront complétés petit à petit. Seul le résultat d'authentification ajouté par le serveur de réception est pris en compte.

**Import d'Apple Mail.** Sur ce Mac, la liste se trouve dans `~/Library/Preferences/com.apple.cmfsyncagent.plist` (structure lue le 01/12/2026, 734 entrées, adresses et numéros). Depuis le 02/12/2026, MAiLS la lit directement : une exception au bac à sable ouvre ce seul fichier en lecture. S'il manque ou ne se lit pas, une fenêtre d'ouverture le demande ; les règles de Mail passent toujours par cette fenêtre. Ce format n'est pas documenté par Apple : s'il change, l'import le signale et n'importe rien. Les numéros de téléphone sont ignorés. Les noms viennent de Contacts, avec votre autorisation. MAiLS n'écrit rien dans Apple Mail.

**Limites.** Un filtre local laisse passer des messages et peut se tromper. Chaque classement s'explique et s'annule.

## Tests prévus

Rendu des signatures (HTML sans lien distant, texte), extraction sur des exemples fictifs, règles d'hameçonnage et classement, import d'un fichier de blocage fabriqué pour les essais, déplacements sur le faux serveur IMAP et Dovecot.
