"""MAiLS, document « Présentation » (FR | EN)."""
from socle_pdf import *

SEC = ("Présentation", "Overview")
d = Doc("presentation", SEC, "cover-presentation.jpg")
d.cover(("Un client de messagerie pour Mac, rapide au clavier, qui ne change votre courrier que lorsque vous le demandez.",
         "A keyboard-friendly mail client for the Mac that changes your mail only when you ask it to."))
d.toc()

d.opener("1", ("Ce que fait MAiLS", "What MAiLS does"),
         ("iCloud, Gmail et les autres comptes IMAP dans une fenêtre claire, avec de grands arbres de dossiers.",
          "iCloud, Gmail and other IMAP accounts in one clear window, large folder trees included."),
         "start.jpg", SEC)

d.add(title(SEC, ("Quatre points forts", "Four strong points")) +
      cards([("Tout au clavier", "Archiver, jeter, étiqueter, répondre : une touche suffit. La palette ⌘K fait le reste.", "Keyboard first", "Archive, delete, label, reply: one key each. The ⌘K palette does the rest."),
             ("Prudent avec vos messages", "La synchronisation et la lecture ne modifient rien. Un déplacement attend 8 secondes et s'annule.", "Careful with your mail", "Syncing and reading change nothing. A move waits 8 seconds and can be undone."),
             ("Méfiant par défaut", "Hameçonnage signalé avec ses raisons, images de suivi jamais chargées, vue d'origine sans JavaScript.", "Wary by default", "Phishing flagged with its reasons, tracking images never loaded, original view without JavaScript."),
             ("Sur votre Mac", "Filtrage, suggestions de dossiers et reports restent en local. Le mot de passe va dans le Trousseau.", "On your Mac", "Filtering, folder suggestions and snoozes stay local. The password goes into the Keychain.")]) +
      stats([("4", ("langues : français, anglais, espagnol, italien", "languages: English, French, Spanish, Italian")),
             ("14 + 12", ("modèles de signature, Classic et Design", "signature templates, Classic and Design")),
             ("3", ("modes en plus de la liste classique", "modes on top of the classic list"))]),
      SEC)

d.add(title(SEC, ("La fenêtre", "The window")) +
      shot("reception", ("Dossiers, liste et message ouvert avec ses pièces jointes. Les données sont inventées.",
                         "Folders, list and open message with its attachments. The data is made up.")), SEC)

d.add(title(("Pourquoi", "Why"), ("Pour qui ?", "Who is it for?")) +
      text(["MAiLS s'adresse à ceux qui trient beaucoup de courrier et préfèrent le faire sans quitter le clavier. Les gros comptes y gardent leurs centaines de dossiers : « Aller à un dossier » retrouve le bon, et les dossiers épinglés restent sous la main.",
            "Aucun compte en ligne supplémentaire n'est demandé : MAiLS parle à votre fournisseur, et vérifie une fois par jour sur GitHub s'il existe une nouvelle version."],
           ["MAiLS is for people who sort a lot of mail and would rather not leave the keyboard. Large accounts keep their hundreds of folders: Go to a folder finds the right one, and pinned folders stay close.",
            "There is no extra online account to create. MAiLS talks to your provider, and checks GitHub once a day for a new version."], tags=True) +
      note(("Outlook et Hotmail ne sont pas encore pris en charge, et la connexion par la page de Google est réservée aux testeurs inscrits. Les autres comptes Gmail passent par un mot de passe d'application.",
            "Outlook and Hotmail are not supported yet, and signing in through Google's page is limited to listed testers. Other Gmail accounts use an app password.")),
      SEC)

d.opener("2", ("Lire et trier", "Read and sort"),
         ("Une liste qui se vide : actions au clavier, étiquettes, reports et trois modes au choix.",
          "A list you can empty: keyboard actions, labels, snoozes and three optional modes."),
         "sort.jpg", SEC, right=True)

d.add(title(SEC, ("Trois modes et des étiquettes", "Three modes and labels")) +
      table((["Outil", "Ce qu'il apporte"], ["Tool", "What it gives you"]),
            [(["Flux", "Un message non lu à la fois, à traiter puis passer au suivant."], ["Flow", "One unread message at a time: deal with it, move on."]),
             (["Personnes", "Tous les échanges avec un correspondant au même endroit."], ["People", "Everything exchanged with one person in one place."]),
             (["Tableau", "À répondre, À lire, En attente, Fait."], ["Board", "To reply, To read, Waiting, Done."]),
             (["Étiquettes", "Drapeaux de couleur d'Apple Mail, avec échéance, visibles sur l'iPhone."], ["Labels", "Apple Mail colour flags with due dates, visible on iPhone."]),
             (["Plus tard", "Reporter un message ou demander un rappel sans réponse."], ["Later", "Snooze a message or ask for a reminder if nobody replies."])]) +
      note(("Les modes sont désactivés à l'installation. La liste classique reste toujours là.",
            "Modes are off when you install. The classic list is always there.")),
      SEC)

d.add(title(SEC, ("Le Tableau", "The Board")) +
      shot("tableau", ("À répondre, À lire, En attente, Fait.", "To reply, To read, Waiting, Done.")), SEC)

d.opener("3", ("Écrire", "Write"),
         ("Mise en page, aperçu chez le destinataire, envoi annulable ou programmé, et un atelier de signatures.",
          "Formatting, recipient preview, undo or scheduled send, and a signature studio."),
         "write.jpg", SEC)

d.add(title(SEC, ("Rédiger et envoyer", "Compose and send")) +
      cards([("Aperçu avant envoi", "⇧⌘P montre le message comme le recevra le destinataire, et avertit s'il est trop lourd.", "Preview before sending", "⇧⌘P shows the message as the recipient will get it, and warns if it is too large."),
             ("Envoi annulable", "10, 20 ou 30 secondes pour se raviser, ou une date d'envoi. Rien ne repart en double après une coupure.", "Undo send", "10, 20 or 30 seconds to change your mind, or a send date. Nothing goes twice after a dropped connection."),
             ("Signatures", "Modèles avec photo, logo et réseaux, exportables vers d'autres logiciels de messagerie.", "Signatures", "Templates with photo, logo and networks, exportable to other mail apps."),
             ("PDF", "⇧⌘E exporte un message en PDF paginé, au texte sélectionnable, en retirant les blocs inutiles.", "PDF", "⇧⌘E exports a message to a paginated PDF with selectable text, leaving out the blocks you choose.")]),
      SEC)

d.add(title(SEC, ("Répondre", "Replying")) +
      shot("ecrire", ("Le panneau d'écriture, avec le message cité replié.", "The writing panel, with the quoted message collapsed.")), SEC)

d.opener("4", ("Protéger", "Protect"),
         ("Le courrier douteux est signalé. Vous gardez la décision.",
          "Doubtful mail is flagged. The decision stays yours."),
         "protect.jpg", SEC, right=True)

d.add(title(SEC, ("Un message suspect", "A suspicious message")) +
      shot("suspect", ("Les raisons sont listées et le lien est désactivé.", "The reasons are listed and the link is disabled.")), SEC)

d.add(title(SEC, ("Sécurité et agent IA", "Safety and AI agent")) +
      bullets([("Connexions chiffrées seulement, appli dans le bac à sable de macOS.", "Encrypted connections only, app in the macOS sandbox."),
               ("Supprimer veut dire déplacer dans la corbeille. L'effacement définitif demande confirmation.", "Delete means move to Trash. Permanent erasing asks for confirmation."),
               ("Un accès pour agent IA (MCP), désactivé au départ et limité à ce Mac. Il ne peut pas envoyer de courrier.", "An access for AI agents (MCP), off by default and limited to this Mac. It cannot send mail."),
               ("Aucun filtre n'attrape tout : un message sans avertissement n'est pas forcément sûr.", "No filter catches everything: a message with no warning is not necessarily safe.")]) +
      identity("MAiLS fait partie du DESKTOP MAC TOOLKIT. Libre et gratuit, licence MIT. macOS 15 ou plus, Apple Silicon.",
               "MAiLS is part of the DESKTOP MAC TOOLKIT. Free and open source, MIT license. macOS 15 or later, Apple silicon."),
      SEC)
