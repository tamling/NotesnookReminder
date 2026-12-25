# NotesnookReminder v1.3 (2026.12.25)

Menüleisten-App für Notesnook-Reminder. Synchronisiert direkt mit dem eigenen Notesnook-Server.

## Installieren
```
git clone https://github.com/tamling/NotesnookReminder.git ~/NotesnookReminder
bash ~/NotesnookReminder/install.sh
bash ~/NotesnookReminder/login.sh
```

Voraussetzungen: Node.js 26+, Xcode oder Command Line Tools, Server erreichbar.
`login.sh` fragt nach der Serveradresse und nutzt die Ports 5264 (Sync), 8264 (Anmeldung), 7264 (Events) und 6264 (Monograph).

## Erinnern
- Fällige Reminder kommen als macOS-Mitteilung mit Ton und den Knöpfen „Erledigt“ und „In 10 min“.
- Damit sie stehen bleiben: Systemeinstellungen > Mitteilungen > NotesnookReminder, Stil auf dauerhaft stellen.
- Verpasste Reminder erscheinen beim nächsten Start oder Sync.
- Die App startet bei der Anmeldung. Abschalten: Systemeinstellungen > Allgemein > Anmeldeobjekte.

## Ampel
- Grün: Erlaubt, dauerhaft sichtbar, mit Ton und alle Reminder eingeplant
- Gelb: Erlaubt, aber ohne Ton oder nur kurz sichtbar
- Rot: Nicht erlaubt, nicht sichtbar oder ein Reminder fehlt in der Planung

## Ablage
- App: `/Applications/NotesnookReminder.app`
- Helfer und Daten: `~/Library/Application Support/NotesnookReminder`
- Schlüssel und Sitzung: macOS-Schlüsselbund, Dienst `notesnook-reminder`

## Datenformat in Notesnook
- Kategorie: `#Name` allein in der ersten Zeile der Beschreibung
- Erledigt: Reminder deaktiviert

## Verschlüsselung
- Zum Server: Jeder Reminder wird auf dem Mac verschlüsselt, Transport nur über HTTPS.
- Server sieht: ID, Art des Eintrags, Anzahl und Zeitpunkt der Übertragung.
- Auf dem Mac: Datenbank verschlüsselt, Schlüssel im Schlüsselbund, kein Protokoll.
- Im Klartext: Server-Adressen und E-Mail in der Konfiguration, sowie Titel und Kategorie in den Mitteilungen, die macOS selbst verwaltet.

## Lizenz
Der Helfer baut auf notesnook-mcp und dem Notesnook-Kern auf (beide GPL-3.0-or-later).
