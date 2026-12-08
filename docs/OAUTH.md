# Connexion Google et Microsoft : inscrire MAiLS

MAiLS sait se connecter à Gmail et à Outlook par la page du fournisseur (OAuth 2.0 avec PKCE, client public, sans secret). Il lui manque deux identifiants, qu'on obtient en inscrivant l'appli chez Google et chez Microsoft. Ces identifiants ne sont pas secrets : ils vont dans `Sources/MAiLSCore/Auth/OAuthClients.swift`.

## Microsoft (Outlook.com, Hotmail, Microsoft 365)

1. Ouvrir https://entra.microsoft.com avec ton compte Microsoft, puis « Applications » › « Inscriptions d'applications » › « Nouvelle inscription ».
2. Nom : `MAiLS`. Types de comptes : « Comptes dans un annuaire d'organisation et comptes Microsoft personnels ».
3. URI de redirection : plateforme « Client public/natif (mobile et bureau) », valeur `msauth.fr.stephan.mails://auth`. Créer.
4. Dans « Authentification », ajouter une seconde URI `msauth.fr.stephan.mails.dev://auth` (version de développement) et mettre « Autoriser les flux de clients publics » sur Oui.
5. Dans « Autorisations d'API » › « Ajouter une autorisation » › « Microsoft Graph » › « Autorisations déléguées », cocher `IMAP.AccessAsUser.All`, `SMTP.Send`, `offline_access`, `openid` et `email`.
6. Copier l'« ID d'application (client) » de la page « Vue d'ensemble » et me le donner.

L'inscription est gratuite et ne demande pas de vérification pour les comptes personnels.

## Google (Gmail), en mode test

1. Ouvrir https://console.cloud.google.com, créer un projet `MAiLS`.
2. « API et services » › « Bibliothèque » : activer l'API Gmail.
3. « Google Auth Platform » (écran de consentement) : type « Externe », nom `MAiLS`, ton adresse comme contact. Dans « Accès aux données », ajouter le champ d'application `https://mail.google.com/`. Dans « Audience », laisser l'état « Test » et ajouter comme utilisateurs de test les adresses Gmail qui se connecteront (100 au plus).
4. « Clients » › « Créer un client » : type d'application « iOS », ID du bundle `fr.stephan.mails`.
5. Copier l'ID client (il finit par `.apps.googleusercontent.com`) et me le donner.

En mode test, Google retire l'autorisation au bout de 7 jours : MAiLS affichera alors « autorisation retirée par Google » et proposera « Se reconnecter… ». Pour lever cette limite et ouvrir Gmail au public, il faut faire vérifier l'appli par Google, avec un audit de sécurité annuel payant (CASA) pour l'accès complet au courrier.

## Ensuite

Je recopie les deux identifiants dans `OAuthClients.swift`, je recompile, puis tu ajoutes un compte par « Compte › Ajouter un compte… » en choisissant Gmail ou Outlook.
