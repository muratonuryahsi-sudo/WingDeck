# WingDeck

Ein persönliches Dashboard für macOS, das neben dem Hauptbildschirm lebt: auf dem iPad über Sidecar oder auf einem
hochkant gestellten Monitor. Es zeigt den Zustand des Mac, den Stand meiner KI-Tools, den Stromverbrauch in der
Wohnung und steuert Licht, Steckdosen und den Saugroboter. Alles lokal, ohne eigenen Server.

Entstanden als Alternative zu einem Stream Deck, das nur Knöpfe kann: WingDeck zeigt auch, *was gerade los ist*.

## Seiten

Oben wechseln Mac, Studium, Zuhause und Deck zwischen den Seiten. Das Deck zeigt die Audioauswahl, Spotify und alle Tasten aus `deck.json` ohne Scrollen. Änderungen an `deck.json` werden automatisch geladen.

**Mikrofon:** Die Taste schaltet den macOS-Standardeingang stumm. Bietet dieser keine Stummschaltung (z. B. ein iPad über USB), schaltet WingDeck zuerst das interne Mikrofon stumm und wählt es anschließend als Eingang aus. Ein zweiter Druck stellt den vorherigen Eingang wieder her. Apps, die das iPad direkt verwenden, können weiterhin Ton empfangen. Dort die Stummschaltung der jeweiligen App verwenden.

„iPad automatisch verbinden“ prüft beim Start, nach dem Aufwachen und bei USB-Änderungen den Eingang. Ist genau ein iPad angeschlossen und der interne Eingang nicht stumm, wählt WingDeck das USB-iPad. Fehlt der Audioeingang, versucht WingDeck mit der Berechtigung „Bedienungshilfen“ die Taste „Aktivieren“ in Audio-MIDI-Setup zu drücken. Das iPad muss gegebenenfalls entsperrt und dem Mac vertraut werden. Danach im Mikrofonmenü „Erneut verbinden“ wählen. Die Wahl eines anderen Eingangs im Deck schaltet die Automatik aus. GarageBand und dessen Monitor bleiben unter Kontrolle des iPad.

Im Mikrofonmenü aktiviert „iPad-Pegel im Deck“ den lokalen Pegelmesser für den ausgewählten USB-Eingang mit „iPad“ im Namen. Dafür benötigt WingDeck Mikrofonzugriff. „Bereit“ bedeutet, dass WingDeck keinen Audiostream geöffnet hat. Erst wenn eine andere Anwendung genau diesen Eingang nutzt und das Deck geöffnet ist, beginnt die Messung. WingDeck beobachtet dazu CoreAudio-Ereignisse, ohne im Leerlauf regelmäßig abzufragen. Beim letzten externen Nutzer endet die Messung. Eine in der Konferenz-App aktivierte Stummschaltung kann den Eingang weiter belegen. Grün zeigt ein Signal über −55 dBFS an. Nach zwei ruhigen Sekunden wird die Anzeige gelb. Es werden keine Audiodaten gespeichert oder übertragen. Andere iPad-Töne können ebenfalls ausschlagen. Die Anzeige prüft nicht, welches Gerät eine Konferenz-App verwendet.

„Internes Mikrofon als Ersatz“ ist standardmäßig aktiv, auch auf anderen Seiten. Verschwindet das ausgewählte USB-iPad, meldet Deck die Trennung rot und versucht, den macOS-Standardeingang auf das interne Mikrofon umzustellen. WingDeck hebt dabei keine Stummschaltung auf. Stille allein löst keinen Wechsel aus. Nach dem Wiederanschließen das gewünschte Gerät prüfen. macOS kann unabhängig davon selbst umschalten.

Mit „Bildschirm füllen“ und „Immer im Vordergrund“ überdeckt WingDeck auf dem Nebenbildschirm und auf dem MacBook-Bildschirm auch Menüleiste und Dock; der Inhalt beginnt unter der Kerbe. Mit ⌃⌥⌘W lässt sich das Dashboard ausblenden.

| Seite | Inhalt |
|---|---|
| **Lokale Seiten** | Auf der Mac-Seite lokale Server aus `.claude/launch.json` starten, öffnen und stoppen. Laufende HTML-Server im Suchordner erscheinen auch ohne Konfiguration. Suchordner unter Einstellungen → Allgemein ändern (Standard `~/workspace`). |
| **System** | CPU, Arbeitsspeicher, Akku, Netzwerk, Laufzeit, Laufwerke und die Prozesse mit der höchsten Last |
| **Deck** | Mikrofon und Audioausgabe des Mac wählen, einschließlich des iPhone-Mikrofons über die Integrationskamera. Frei belegbare Knöpfe: Apps, Dateien, URLs, Kurzbefehle, Shell-Skripte, Tastenkombinationen, Licht |
| **Light** | Govee-Leuchte über die lokale LAN-API: Ein/Aus, Helligkeit, Weißton, Farbe, Segmente, Szenen |
| **AI** | Verbleibende Limits und Reset-Zeiten je Zeitfenster für Claude, Codex, Copilot und Antigravity; Zustand, Tempo und Token des lokalen Modells |
| **Studium** | Lernplan und Fortschritt vom eigenen Lernserver: Aufgabe des Tages, Tage bis zu den Klausuren, Woche zum Blättern, Stand je Thema, Trefferquote und Fehlergründe. Ohne Verbindung bleibt der letzte Stand sichtbar |
| **Strom** | Drei Smart-Life-Steckdosen: Live-Leistung, Kosten heute/gestern, dieser und letzter Monat, Gesamtsumme, alle Monate je Steckdose, fehlende Stunden aus der Tuya-Cloud, Hochrechnung, 30-Tage-Verlauf, eigene Gerätenamen, Schalten mit Sicherheitsabfrage |
| **Roborock** | Status, Akku, Start/Pause/Station, Räume und Modus (Saugen, Wischen, Stärke, Wasser), Verbrauchsteile, letzte Reinigungen |

Bedienung per Finger wie am iPhone: Seiten folgen dem Wischen und rasten ein. Auf dem Trackpad wechselt
waagerechtes Zwei-Finger-Wischen die Seite. Dazu globale Tastenkürzel
(⌃⌥⌘W ein-/ausblenden, ⌃⌥⌘→ nächster Bildschirm, ⌃⌥⌘1–4 Mac, ⌃⌥⌘5 Deck, ⌃⌥⌘6–8 Zuhause, ⌃⌥⌘9 Studium).

## Technik

- **Swift 6, SwiftUI und AppKit**, Observation, Swift Charts; macOS 27, keine Fremdbibliotheken in der App
- **Fenster:** nicht aktivierendes `NSPanel`, das sich auf den gewählten Bildschirm legt und dem Hauptfenster
  den Fokus nicht wegnimmt; Bildschirmwechsel und Sidecar-Verbindungen werden erkannt
- **Seitenwechsel:** eigener Pager auf Basis der Scroll-Ereignisse, mit Richtungssperre, Vorhersage über die
  Wischgeschwindigkeit und Gummiband am Rand
- **Systemwerte** direkt aus Mach, `sysctl`, `getifaddrs` und IOKit
- **Geräte im Heimnetz:**
  - Govee in Swift über UDP (LAN-API), Szenen über die Govee-Cloud
  - Steckdosen (Tuya-Protokoll 3.4) und Roborock über kleine Python-Helfer (`scripts/`), die WingDeck als
    Kindprozesse startet und überwacht. Sie schreiben JSON, die App liest es und schickt Befehle
  - Verbrauch der Steckdosen wird lokal in SQLite mitgezählt, weil die Hersteller-Cloud keine Historie herausgibt
- **KI-Limits** aus lokalen Dateien und Kommandozeilen der Tools; Zugangsdaten nur aus dem Schlüsselbund
- **Tests:** knapp 90 Tests mit Swift Testing für die reine Logik (Rechenregeln, Parser, Pager-Mathematik,
  Befehlsaufbau). Systemaufrufe und Netzwerk sind davon getrennt, damit die Logik ohne Geräte testbar bleibt

```
WingDeck/
  Views/      Seiten und Einstellungen (SwiftUI)
  Display/    Fenster, Bildschirmwahl, Sidecar
  System/     Systemwerte (Sampler + reine Rechenlogik)
  Actions/    Knöpfe, Tastenkombinationen, Govee-LAN
  Light/      Govee-Cloud und Lichtsteuerung
  Usage/      KI-Limits
  Study/      Lernplan und Fortschritt
  Plugs/      Steckdosen
  Roborock/   Saugroboter
  Helpers/    Python-Helfer als Kindprozess
scripts/      Installation, Python-Helfer, Icon-Generator
```

## Datenschutz

Schlüssel, Tokens und Anmeldungen liegen nur auf dem Mac (Schlüsselbund bzw. Dateien mit `chmod 600` im
Home-Verzeichnis), nie im Repository. Die Geräte werden im lokalen Netz angesprochen.

## Selbst bauen

Gebaut für mein eigenes Setup, daher ohne Installer. Mit Xcode 27:

```bash
./scripts/install.sh   # Release-Build nach ~/Applications/WingDeck.app
```

Die Seiten für Steckdosen und Roborock brauchen zusätzlich eine Python-Umgebung mit `tinytuya` bzw.
`python-roborock` und die eigenen Gerätezugänge. Ohne sie zeigen die Seiten, was fehlt.

Tests:

```bash
xcodebuild -project WingDeck.xcodeproj -scheme WingDeck -destination 'platform=macOS' -only-testing:WingDeckTests test
```

## Schlaf-Timer

Der Mond oben in der Leiste öffnet den Schlaf-Timer: 15 bis 120 Minuten antippen oder eine eigene Zeit ab einer Minute einstellen, danach pausiert WingDeck die laufende Wiedergabe, schaltet die Bildschirme aus und versetzt den Mac in den Ruhezustand, auch wenn andere Apps ihn wach halten. Die Restzeit steht auf jeder Seite in der Leiste. In der letzten Minute erscheint der Dialog von selbst, ein Tipp verlängert um 15 Minuten. Geht der Mac vorher in den Ruhezustand oder wird WingDeck beendet, verfällt der Timer.

Zum Ausprobieren ohne Ruhezustand (Debug-Build): `-demo -schlafprobe`. Der Timer startet sofort und läuft rund eine Minute, die Wiedergabe wird echt pausiert.

## Monitore im Deck

„System → Monitore“ öffnet die Regler. Fehlt die Gruppe System, erscheint die Taste in der ersten Gruppe. Für die Hardwarewerte benötigt WingDeck m1ddc 1.3.3 oder neuer in /opt/homebrew/bin oder /usr/local/bin sowie DDC/CI am Bildschirm. Nicht verfügbare Regler bleiben gesperrt. Der Bildmodus des Monitors kann die Wirkung einzelner Regler einschränken.

- „Testbild“ zeigt identische sRGB-Flächen auf den erkannten Bildschirmen. Gleiche Reglerwerte ergeben auf unterschiedlichen Panels nicht zwingend gleiche Farben.
- „Gekoppelt“ verschiebt die Werte relativ zueinander bis zur jeweiligen Grenze. Die Tasten + und − erlauben Einzelschritte.
- „Mitteltöne“ passt die aktuelle SDR-Kurve in macOS an. Bei 0 bleibt sie unverändert. Beim regulären Beenden wird die eigene Korrektur zurückgenommen, sofern keine andere Software die Kurve ersetzt hat. Nach einem Profilwechsel oder Neustart das gewünschte Profil erneut wählen.
- Das Speichermenü sichert „Tag“ und „Abend“ nach Bildschirm-UUID. „Original“ verwendet die zuerst gelesenen Werte. Die Dateien monitor-originals.json und monitor-presets.json liegen im WingDeck-Ordner unter Application Support.
