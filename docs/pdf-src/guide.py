"""MAiLS, document « Guide » (FR | EN)."""
from socle_pdf import *

d = Doc("guide", ("Guide de l'utilisateur", "User guide"), "cover-guide.jpg")
d.cover(("Ajouter un compte, lire, ranger, écrire et se protéger.",
         "Add an account, read, file, write and stay safe."))
d.toc()

# 1
S = ("Démarrer", "Start")
d.opener("1", ("Prise en main", "Getting started"), ("Ajouter un compte et reconnaître la fenêtre.", "Add an account and find your way around."), "start.jpg", S)
d.add(title(S, ("Ajouter un compte", "Add an account")) +
      steps([("Choisissez le service : iCloud, Gmail, Yahoo, Orange, Free, Fastmail, Infomaniak ou IMAP.", "Choose the service: iCloud, Gmail, Yahoo, Orange, Free, Fastmail, Infomaniak or IMAP."),
             ("Saisissez l'adresse et le mot de passe. Beaucoup de services demandent un mot de passe d'application.", "Enter the address and password. Many services ask for an app password."),
             ("MAiLS vérifie la réception et l'envoi, puis range le mot de passe dans le Trousseau.", "MAiLS checks receiving and sending, then stores the password in the Keychain.")]) +
      note(("Pour Gmail, la page de connexion de Google est encore en mode test : sauf si vous êtes inscrit comme testeur, prenez le mot de passe d'application. Outlook n'est pas encore pris en charge.",
            "For Gmail, Google's sign-in page is still in test mode: unless you are a listed tester, use an app password. Outlook is not supported yet.")) +
      h3(("Plusieurs comptes", "Several accounts")) +
      text("Ajoutez-les par le menu Compte. La barre latérale montre alors une Réception et des Envoyés communs, avec une bande de couleur par compte.",
           "Add them from the Account menu. The sidebar then shows a common Inbox and Sent, with a colour stripe for each account."), S)

# 2
S = ("Lire", "Read")
d.opener("2", ("Lire", "Reading"), ("Messages, conversations, dossiers et pièces jointes.", "Messages, conversations, folders and attachments."), "read.jpg", S, right=True)
d.add(title(S, ("La fenêtre", "The window")) +
      cards([("Lecture ou Original", "Le texte seul, ou la mise en page d'origine sans JavaScript ni contenu distant. Les images distantes attendent votre clic.", "Reading or Original", "Plain text, or the original layout with no JavaScript and nothing remote. Remote images wait for your click."),
             ("Conversations", "Les réponses sont regroupées d'après les en-têtes, jamais d'après l'objet. Désactivable.", "Conversations", "Replies are grouped by their headers, never by subject. You can turn it off."),
             ("Dossiers", "⌘J pour aller à un dossier, ⌥⌘N pour en créer un. Épinglez ceux que vous ouvrez souvent.", "Folders", "⌘J to go to a folder, ⌥⌘N to create one. Pin the ones you open often."),
             ("Recherche", "⌘F, avec from:, to: et is:unread.", "Search", "⌘F, with from:, to: and is:unread."),
             ("Pièces jointes", "Aperçu avec Coup d'œil, enregistrement un par un ou tout ensemble. Pas d'aperçu pour les programmes.", "Attachments", "Quick Look preview, save one by one or all at once. No preview for programs."),
             ("Résumé et traduction", "Le résumé demande Apple Intelligence. La traduction est celle de macOS. Rien ne quitte le Mac.", "Summary and translation", "Summaries need Apple Intelligence. Translation is the macOS one. Nothing leaves the Mac.")]), S)

d.add(title(S, ("La réception", "The Inbox")) +
      shot_marked("reception", [(3, 20), (33, 86), (90, 37), (63, 4)],
                  [("Boîtes, filtres et section « À traiter ».", "Mailboxes, filters and the To do section."),
                   ("La liste, avec les étiquettes et les pastilles Pub ou Suspect.", "The list, with labels and the Ad or Suspicious tags."),
                   ("Le message ouvert, ses actions et l'aperçu des pièces jointes.", "The open message, its actions and attachment previews."),
                   ("L'atelier de signatures.", "The signature studio.")]), S)

# 3
S = ("Ranger", "File")
d.opener("3", ("Ranger", "Filing"), ("Les touches, les étiquettes et ce qui peut attendre.", "Keys, labels and what can wait."), "sort.jpg", S)
d.add(title(S, ("Au clavier", "From the keyboard")) +
      table((["Action", "Touches"], ["Action", "Keys"]),
            [(["Archiver", "E ou ⌃⌘A"], ["Archive", "E or ⌃⌘A"]),
             (["Mettre à la corbeille", "⌫ ou #"], ["Move to Trash", "⌫ or #"]),
             (["Lu ou non lu", "M ou ⇧⌘U"], ["Read or unread", "M or ⇧⌘U"]),
             (["Annuler", "Z ou ⌘Z"], ["Undo", "Z or ⌘Z"]),
             (["Indésirables", "⇧⌘J"], ["Junk", "⇧⌘J"]),
             (["Déplacer dans un dossier", "⇧⌘M"], ["Move to a folder", "⇧⌘M"]),
             (["Suivant ou précédent", "J / K"], ["Next or previous", "J / K"]),
             (["Reporter", "H"], ["Snooze", "H"])]) +
      note(("Un déplacement attend 8 secondes avant de partir vers le serveur. L'effacement définitif n'existe que dans la Corbeille et les Indésirables, avec confirmation.",
            "A move waits 8 seconds before it reaches the server. Permanent erasing exists only in Trash and Junk, and asks first.")), S)

d.add(title(S, ("Étiquettes, reports, suggestions", "Labels, snoozes, suggestions")) +
      h3(("Étiquettes", "Labels")) +
      text("F puis un chiffre : À répondre, À payer, En attente, À lire, Important, Perso, Un jour. ⇧F fixe une échéance, ⌥F marque comme fait. Ce sont des drapeaux de couleur d'Apple Mail.",
           "F then a digit: To answer, To pay, Waiting, To read, Important, Personal, Someday. ⇧F sets a due date, ⌥F marks it done. They are Apple Mail colour flags.") +
      h3(("Plus tard", "Later")) +
      text("Reportez à ce soir, demain matin, lundi ou une autre date, ou demandez un rappel à 2 ou 7 jours sans réponse. MAiLS doit être ouverte.",
           "Snooze until this evening, tomorrow morning, Monday or another date, or ask for a reminder after 2 or 7 days without a reply. MAiLS has to be open.") +
      h3(("Suggestions de dossiers", "Folder suggestions")) +
      text("Un clic droit propose jusqu'à trois dossiers d'après vos rangements, avec la raison. Rien n'est déplacé sans vous.",
           "A right-click suggests up to three folders from the way you filed before, with the reason. Nothing moves without you.") +
      h3(("Trois modes", "Three modes")) +
      text("Flux, Personnes et Tableau s'activent dans Réglages › Modes. ⌘1 à ⌘4 en changent, Échap revient à la liste, ⌘K ouvre la palette.",
           "Flow, People and Board are turned on in Settings › Modes. ⌘1 to ⌘4 switch, Esc goes back to the list, ⌘K opens the palette."), S)

d.add(title(S, ("Le Tableau", "The Board")) +
      shot("tableau", ("Chaque message dans sa colonne. Glissez une carte quand la situation change.",
                       "Each message in its column. Drag a card when things change.")), S)

# 4
S = ("Écrire", "Write")
d.opener("4", ("Écrire et envoyer", "Writing and sending"), ("Le panneau d'écriture, l'envoi et les signatures.", "The writing panel, sending and signatures."), "write.jpg", S, right=True)
d.add(title(S, ("Un message", "A message")) +
      table((["Action", "Touches"], ["Action", "Keys"]),
            [(["Nouveau message", "⌘N ou C"], ["New message", "⌘N or C"]),
             (["Répondre, à tous", "⌘R, ⇧⌘R"], ["Reply, reply all", "⌘R, ⇧⌘R"]),
             (["Transférer", "⇧⌘F"], ["Forward", "⇧⌘F"]),
             (["Aperçu chez le destinataire", "⇧⌘P"], ["Recipient preview", "⇧⌘P"]),
             (["Ranger le brouillon", "⌘S"], ["Save the draft", "⌘S"]),
             (["Envoyer", "⇧⌘D"], ["Send", "⇧⌘D"])]) +
      text("La barre du panneau règle police, couleurs, listes, liens et alignement. Une image peut se placer dans le texte. Selon le réglage, l'envoi s'annule pendant 10, 20 ou 30 secondes ; il peut aussi être programmé. Les messages en attente sont dans la boîte d'envoi, et ne partent que si MAiLS est ouverte.",
           "The panel bar sets fonts, colours, lists, links and alignment. A picture can sit inside the text. Depending on the setting, you can undo a send for 10, 20 or 30 seconds, or schedule it. Waiting messages sit in the Outbox and only leave while MAiLS is open."), S)

d.add(title(S, ("Répondre", "Replying")) +
      shot("ecrire", ("Le panneau d'écriture glisse à droite. Le message cité reste à part, replié.",
                      "The writing panel slides in from the right. The quoted message stays apart, collapsed.")), S)

d.add(title(("Écrire", "Write"), ("L'atelier (⇧⌘G)", "The studio (⇧⌘G)")) +
      steps([("Choisissez un modèle, Classic (14) ou Design (12).", "Pick a template, Classic (14) or Design (12)."),
             ("Remplissez vos coordonnées, vos réseaux, une photo à recadrer, un logo, une bannière.", "Fill in your details and networks, add a photo you can crop, a logo and a banner."),
             ("Cliquez un élément de l'aperçu pour changer sa police, sa taille ou sa couleur.", "Click an element in the preview to change its font, size or colour."),
             ("Utilisez-la dans MAiLS, ou « Exporter » vers Apple Mail, Gmail, Outlook, Thunderbird, iPhone et iPad.", "Use it in MAiLS, or Export it to Apple Mail, Gmail, Outlook, Thunderbird, iPhone and iPad.")]) +
      note(("Les images voyagent avec la signature : rien n'est chargé depuis un serveur.",
            "Images travel with the signature: nothing is loaded from a server.")), S)

d.add(title(("Écrire", "Write"), ("L'aperçu", "The preview")) +
      shot("signatures", ("Vos informations à gauche, l'aperçu chez le destinataire à droite.",
                          "Your details on the left, the recipient's view on the right.")), ("Écrire", "Write"))

# 5
S = ("Protéger", "Protect")
d.opener("5", ("Se protéger", "Staying safe"), ("Filtrage, désabonnement et accès pour un agent.", "Filtering, unsubscribing and agent access."), "protect.jpg", S)
d.add(title(S, ("Courrier douteux", "Doubtful mail")) +
      text("MAiLS signale ce qui ressemble à du hameçonnage, donne les raisons et coupe les liens. Il repère les publicités et les lettres d'information. Au départ, il se contente de signaler : seuls les expéditeurs bloqués (⇧⌘B) sont déplacés, sauf si vous activez le rangement automatique.",
           "MAiLS flags what looks like phishing, gives the reasons and disables the links. It detects ads and newsletters. At first it only flags: it moves blocked senders (⇧⌘B), and nothing else unless you turn on automatic filing.") +
      h3(("Désabonnement et pisteurs", "Unsubscribe and trackers")) +
      text("Quand une lettre annonce le désabonnement en un clic, U le propose et demande confirmation. Les images de suivi ne sont jamais chargées.",
           "When a newsletter announces one-click unsubscribe, U offers it and asks you to confirm. Tracking images are never loaded.") +
      h3(("Accès pour un agent IA", "AI agent access")) +
      text("Désactivé au départ (Réglages › Agent), limité à ce Mac, avec une clé. Vous choisissez les dossiers ; le message sélectionné et ceux que vous partagez restent lisibles. Il ne peut ni envoyer ni effacer définitivement. Un e-mail peut contenir un texte écrit pour piloter un agent, et un agent hébergé en ligne reçoit les messages qu'il lit.",
           "Off by default (Settings › Agent), limited to this Mac, with a key. You choose the folders; the selected message and the ones you share stay readable. It cannot send or erase for good. An e-mail can contain text written to steer an agent, and a cloud-hosted agent receives what it reads."), S)

d.add(title(S, ("Un message suspect", "A suspicious message")) +
      shot("suspect", ("Les raisons sont listées, le lien est désactivé, et vous décidez.",
                       "The reasons are listed, the link is disabled, and you decide.")), S)

d.chapter("6", ("Réglages et licence", "Settings and license"))
d.add(title(("Licence", "License"), ("Réglages et licence", "Settings and license")) +
      bullets([("Apparence, couleurs, taille des icônes, fond des messages.", "Appearance, colours, icon size, message background."),
               ("Notifications, désactivées au départ ; pastille des non lus même quand MAiLS est quittée.", "Notifications, off by default; unread badge even while MAiLS is quit."),
               ("Liens mailto: : macOS réserve le choix par défaut à Mail (Mail › Réglages › Général).", "mailto: links: macOS only lets Mail choose the default app (Mail › Settings › General)."),
               ("Mises à jour vérifiées une fois par jour sur GitHub ; la nouvelle version arrive dans Téléchargements.", "Updates checked once a day on GitHub; the new version lands in Downloads.")]) +
      identity("MAiLS fait partie du DESKTOP MAC TOOLKIT. Libre et gratuit, licence MIT. Fourni tel quel, sans garantie.",
               "MAiLS is part of the DESKTOP MAC TOOLKIT. Free and open source, MIT license. Provided as is, without warranty."),
      ("Licence", "License"))
