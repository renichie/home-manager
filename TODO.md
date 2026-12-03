# TODO

## Git-Credential-Setup aufräumen

Der Git Credential Manager (GCM) mit `credentialStore = secretservice` scheitert auf DPC0155 am gnome-keyring (`Failed to open secret service session [0x13]`, `No such secret item at path: /org/freedesktop/secrets/collection/login/354`). Danach fragt Git nach einem Passwort, das GitHub nicht mehr annimmt.

Aktueller Workaround (2026-12-01, nur lokal in `~/.gitconfig-extra`): Für `https://github.com` wird GCM per leerem `helper =` übersprungen und stattdessen `!gh auth git-credential` benutzt. Den doppelten GCM-Helper in `~/.gitconfig-extra` habe ich entfernt, `helper = manager` aus `dotfiles/.gitconfig` bleibt.

Probleme mit dem Setup:

- `~/.gitconfig` ist ein schreibgeschützter Symlink in den Nix-Store, deshalb scheitern Tools wie `gh auth setup-git` oder `git config --global` stillschweigend.
- Die Credential-Konfiguration ist zwischen `dotfiles/.gitconfig` (gemeinsam für alle Hosts) und der nicht versionierten `~/.gitconfig-extra` (pro Rechner) aufgeteilt, und es ist nicht klar, was wohin gehört.
- `credentialStore` hängt am Keyring. Ist der gesperrt oder kaputt, scheitern alle HTTPS-Remotes, auch Azure DevOps und techhub-by-efs.

Ideen:

- [ ] Keyring reparieren (Seahorse: Login-Keyring entsperren, kaputten Eintrag löschen bzw. `git credential-manager erase`) und prüfen, ob GCM danach wieder läuft.
- [ ] Festlegen, welcher Helper für welchen Host zuständig ist (`gh` für github.com/GHE, GCM für Azure DevOps), und das versioniert in Home Manager abbilden, ggf. über `programs.git` und host-spezifische Includes statt einer handgepflegten `~/.gitconfig-extra`.
- [ ] Prüfen, ob für github.com SSH einfacher wäre als HTTPS.
- [ ] Danach den lokalen Workaround aus `~/.gitconfig-extra` wieder entfernen.
