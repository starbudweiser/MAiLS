"""Faux serveur SMTP pour les essais : boucle locale seulement, ne transmet rien.

Utilisateur « test », mot de passe « test ». Chaque message reçu est écrit dans --out
(message-N.eml, et message-N.env pour l'enveloppe). --drop coupe la connexion après DATA sans répondre.
"""
import argparse
import base64
import os
import socketserver


class Handler(socketserver.StreamRequestHandler):
    def say(self, text):
        self.wfile.write((text + "\r\n").encode())

    def handle(self):
        self.say("220 faux serveur")
        sender, recipients, authed = "", [], False
        while True:
            raw = self.rfile.readline()
            if not raw:
                return
            line = raw.decode("utf-8", "replace").rstrip("\r\n")
            verb = line.split(" ")[0].upper()
            if verb == "EHLO":
                self.say("250-faux serveur")
                self.say("250 AUTH PLAIN LOGIN")
            elif verb == "AUTH":
                authed = base64.b64decode(line.split(" ")[2]) == b"\0test\0test"
                self.say("235 ok" if authed else "535 mot de passe refuse")
            elif verb == "MAIL":
                if not authed:
                    self.say("530 authentification demandee")
                    continue
                sender, recipients = line[line.index("<") + 1:line.rindex(">")], []
                self.say("250 ok")
            elif verb == "RCPT":
                address = line[line.index("<") + 1:line.rindex(">")]
                if address.startswith("inconnu"):
                    self.say("550 destinataire inconnu")
                else:
                    recipients.append(address)
                    self.say("250 ok")
            elif verb == "DATA":
                self.say("354 allez-y")
                body = bytearray()
                while True:
                    part = self.rfile.readline()
                    if not part or part == b".\r\n":
                        break
                    body += part[1:] if part.startswith(b".") else part
                if self.server.drop:
                    return
                self.server.count += 1
                base = os.path.join(self.server.out, f"message-{self.server.count}")
                with open(base + ".eml", "wb") as f:
                    f.write(bytes(body))
                with open(base + ".env", "w") as f:
                    f.write("\n".join([sender] + recipients))
                self.say("250 accepte")
            elif verb == "QUIT":
                self.say("221 au revoir")
                return
            else:
                self.say("502 commande inconnue")


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--drop", action="store_true")
    options = parser.parse_args()
    with Server(("127.0.0.1", options.port), Handler) as server:
        server.out, server.drop, server.count = options.out, options.drop, 0
        print("prêt", flush=True)
        server.serve_forever()
