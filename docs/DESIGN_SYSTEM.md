# Design de MAiLS : Flat Round, arrondis « Doux »

**Décision du 01/12/2026** : MAiLS suit le **Flat Round Design de Socle** (section « Flat Round Design » de son README), arrondis de 8 px. Référence qui fait loi : `maquettes/detail.html` (10 écrans, clair sable et sombre). Elle remplace le Socle standard décidé le 14/11/2026.

## Règles
- Couleurs, rayons et tailles de texte : `Sources/MAiLS/UI/Theme.swift`, et nulle part ailleurs. Composants partagés : `UI/Components/Flat.swift` (surfaces, tuiles, pilules, boutons, choix segmenté, champ en capsule, confirmation). `Socle.swift` n'est plus utilisé.
- Rayons : panneau, carte et lignes 8 ; boutons et tuiles 6 ; capsules et champs 12 ; feuilles 18. Filet de 0,5 px ; ombre seulement pour ce qui flotte.
- Fenêtre : panneau de 300 px posé à 8 px, barre d'outils en capsules (44 px), carte de contenu à 60 px du haut. Boutons de fenêtre calés par `UI/Root/WindowSetup.swift` (centre à 31 px, 30 px barre masquée ; ⌥⌘S).
- Sur une surface flottante en sombre, un champ ou un bouton secondaire utilise `Theme.floatingControl` (`control` s'y confondrait).
- Apparence : sombre par défaut, clair sable, Auto (réglages ⌘,). Boutons en casse de phrase. Nom « MAiLS » avec le « i » orange (`Text(branded:)`), jamais dans un menu.

## Logo
- **Couleur du logo, donc du « i »** : orange #FF6B2B, **validée par Stéphan le 15/11/2026** avec l'icône (`assets/MAiLS.icns`, concept A : enveloppe blanche sur fond orange ; sources dans `assets/icon-work/`). Contraste du « i » mesuré : 5,9:1 sur fond sombre, 3,2:1 sur fond clair Socle (sous les 4,5:1 d'un petit texte).
