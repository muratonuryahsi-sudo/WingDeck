# Zwei Seiten (Mac · Zuhause) und Aktionen im Stream-Deck-Stil

Stand: 13.12.2026 · Aufgabe G-017 · Branch `feature/home-mac` (baut auf `feature/widgets` inkl. Agenten auf)

## Warum

Onur: Ein einziger langer Feed mischt Computer und Smart Home und wirkt unübersichtlich. Smart Home soll eine
eigene Seite bekommen, Computer-Infos eine eigene. Der Abschnitt „Aktionen“ wirkt billig: SF-Symbole auf bunten
Flächen statt echter Logos. Er soll wie ein Stream Deck aussehen und können, mit echten App-Logos.

## Teil 1: Zwei Seiten

- **Mac**: Agenten, System, KI, Deck (vorher „Aktionen“). **Zuhause**: Licht, Roborock, Strom.
- Jede Seite ist ein eigener senkrecht scrollender Feed wie bisher (gleiche Widgets, gleicher Stil).
- Schwebende Leiste oben: links ein Segmentschalter „Mac | Zuhause“ (Kapsel, Symbole `laptopcomputer` /
  `house.fill`), rechts davon die Abschnitts-Chips **nur der aktuellen Seite**, dann das Zahnrad.
- Seitenwechsel: Segmentschalter, waagerechtes Wischen (Trackpad/Touch über Sidecar, Schwelle ≈ 80 pt, nur wenn die
  Bewegung klar waagerecht ist) und Tastenkürzel. Weicher Übergang (Slide + Fade, 0,3 s).
- Hintergrund je Seite leicht anders getönt: Mac wie bisher (blau/violett), Zuhause wärmer (grün/türkis), damit
  man sofort sieht, wo man ist.
- Gewählte Seite und Abschnitt werden gemerkt (neuer Schlüssel `selectedDeckPage`, alter `selectedPage` bleibt für
  den Abschnitt kompatibel). Hotkeys ⌃⌥⌘1–7 springen zu Abschnitten in fester Reihenfolge (Mac zuerst) und
  wechseln dabei die Seite.

## Teil 2: Deck (Stream-Deck-Stil)

### Was Stream Decks typischerweise können (Recherche)
App starten/wechseln, Website/Repo öffnen, Ordner öffnen, Medien (Play/Pause, Weiter, Zurück, Lautstärke,
Stumm), Mikrofon stumm mit Zustandsanzeige, Nicht stören/Fokus, Timer/Pomodoro mit Restzeit auf der Taste,
Bildschirm sperren/Displays aus, Screenshot, Hell/Dunkel, Smart-Home-Schalter mit Zustand, Mehrfachaktionen,
Ordner/Profile. Tasten zeigen **Live-Zustand** (Icon ändert sich, z. B. durchgestrichenes Mikro, Cover des
laufenden Songs, Countdown).

### Aussehen
- Tasten wie beim Stream Deck: quadratisch, abgerundet (Radius ≈ 22 % der Kante), fast schwarze Fläche mit sehr
  leichtem Verlauf und feinem Innenrand, Icon groß in der Mitte, Beschriftung klein darunter **innerhalb** der
  Taste. Drücken: kurz eindrücken (scale 0.94) + Haptik/Flash; Fehler: kurz rot pulsieren; Erfolg: kurz grünes
  Häkchen oben rechts.
- **Echte Logos**:
  - `app`: echtes App-Icon über `NSWorkspace.shared.icon(forFile:)` der aufgelösten .app (Xcode, Claude, Chrome,
    Obsidian, Spotify, Figma, Discord …), randlos auf die Taste gesetzt (Icon füllt ≈ 70 %).
  - `url`: Logo der Website. Reihenfolge: `apple-touch-icon.png` der Domain, sonst `favicon.ico`, sonst Google-
    freies Fallback = SF-Symbol `globe`. Einmal laden, in `~/Library/Application Support/WingDeck/icons/` cachen
    (Dateiname = Host). Falls eine installierte App die URL öffnet und die Domain bekannt ist (github.com), reicht
    das Favicon.
  - `open` (Ordner/Datei): echtes Finder-Icon über `NSWorkspace.shared.icon(forFile:)`.
  - Optional pro Taste `icon`: Pfad zu eigener PNG oder App-Name/Bundle-ID, deren Icon genutzt wird (z. B. eine
    Shortcut-Taste mit Spotify-Logo).
  - System-/Medien-Tasten: SF-Symbol weiß auf farbigem Verlauf (wie Elgatos eigene Systemtasten).
- Gruppen als Widget-Karten mit Titel („Apps“, „Medien“, „System“, „Fokus“, „Links“, „Licht“). Tastenraster je
  Karte: hochkant 4 Spalten, quer 6–8 Spalten, Tastengröße aus `WidgetGrid` abgeleitet (≥ 76 pt für Finger).
- Ganz oben in „Deck“ eine breite **Now-Playing-Karte** (nur wenn Spotify läuft): Cover, Titel, Künstler,
  Zurück/Play-Pause/Weiter als große Tasten.

### Neue Aktionstypen (deck.json, abwärtskompatibel)
- `media`: `playpause`, `next`, `previous`, `volumeup`, `volumedown`, `mute` – systemweit über Medientasten-
  Ereignisse (NX_KEYTYPE_*, braucht wie `keys` Bedienungshilfen).
- `system`: `lock` (Bildschirm sperren), `displaysleep`, `darkmode` (umschalten, Zustand live), `micmute`
  (Eingangslautstärke 0 ↔ vorheriger Wert, Zustand live), `screenshot` (⇧⌘5).
- `timer`: Minuten als Zahl, z. B. `"25"`. Taste zeigt laufend Restzeit und einen Ring; erneut tippen = abbrechen;
  am Ende Ton „Glass“ und Mitteilung.
- Neues Feld `group` je Button (Standard: aus dem Typ abgeleitet: app → Apps, url → Links, open → Ordner, media →
  Medien, govee → Licht, sonst System). Neues Feld `icon` (s. o.).
- Live-Zustände (darkmode, micmute, Spotify) fragt ein `DeckLiveState` alle 2 s im Hintergrund ab, nur solange der
  Deck-Abschnitt sichtbar ist bzw. die Mac-Seite aktiv ist.

### Standardbelegung (`DeckConfig.default`, neutral)
Apps: Xcode, Claude, Chrome, Obsidian, Spotify, Figma · Links: GitHub · Ordner: workspace · Medien: Zurück,
Play/Pause, Weiter, Leiser, Lauter, Stumm · System: Mikro stumm, Dunkelmodus, Sperren, Displays aus, Screenshot ·
Fokus: Pomodoro 25, Pause 5 · Licht: Licht an, Licht aus. Auf der Zuhause-Seite erscheinen die Licht-Tasten
zusätzlich als kleine Karte im Abschnitt Licht? **Nein** – Licht hat schon eigene Bedienung; Licht-Tasten bleiben
im Deck.

## Nicht-Ziele
Ordner/Unterseiten im Deck, Bearbeiten der Tasten in der App (weiter über deck.json), MediaRemote (privat).

## Datenschutz/Repo
Keine Favicons, Icons oder privaten Pfade ins Repo; Cache nur lokal. Demomodus: feste Tasten mit App-Icons aus
/System/Applications (Safari, Musik, Kalender …), damit Screenshots ohne private Apps gehen.

## Tests
deck.json alt → neu (ohne group/icon), neue Typen kodieren/dekodieren, Gruppenableitung, Seitenzuordnung der
Abschnitte, Hotkey-Reihenfolge, Timer-Restzeitformat, Favicon-Kandidaten-URLs, Mikro-Umschaltlogik (rein).
