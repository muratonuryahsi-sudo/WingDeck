# Umsetzungsbericht: Seiten Mac/Zuhause und Deck im Stream-Deck-Stil

Datum: 13.12.2026 · Branch `feature/home-mac` · Aufgabe G-017  
Grundlage: `docs/superpowers/specs/2026-12-13-pages-deck-design.md` und `docs/superpowers/plans/2026-12-13-pages-deck-plan.md`

## Umgesetzte Änderungen

1. **Zwei Seiten (`DeckPage`) & Navigation** — `WingDeck/Widgets/DeckSection.swift`, `WingDeck/Navigation.swift`
   - `DeckPage` (`.mac` „Mac“ / `laptopcomputer`, `.home` „Zuhause“ / `house.fill`) mit Abschnittszuordnung: Mac = Agenten, System, KI, Deck; Zuhause = Licht, Roborock, Strom.
   - `DeckSection.actions` heißt in der UI „Deck“ (abwärtskompatibel zu gespeicherten Werten `"Aktionen"` und `"Actions"`).
   - `DeckSection.allCases` und `DeckSection(number:)` in fester Hotkey-Reihenfolge 1–7: Agenten, System, KI, Deck, Licht, Roborock, Strom.
   - Persistenz der Seite unter `selectedDeckPage`, kompatible Übernahme alter `selectedPage`-Werte.
   - `PageSwipeDetector` für klar waagerechtes Wischen (Schwelle 80 pt, Dominanzfaktor 1,6).

2. **Hauptansicht (`DeckView`) & Hintergründe** — `WingDeck/Views/DeckView.swift`
   - Pro Seite ein isolierter `PageFeedView` mit eigener Scroll-Nachverfolgung und eigenem Koordinatenraum.
   - Schwebende Leiste oben: links Segmentschalter „Mac | Zuhause“, rechts daneben nur die Abschnitts-Chips der aktiven Seite, rechts das Zahnrad.
   - Seitenwechsel über Segmentschalter, waagerechtes Wischen und Hotkeys ⌃⌥⌘1–7 mit Slide+Fade-Übergang (0,3 s).
   - Seitenspezifische Hintergrundtönung in `DeckBackground` (Mac blau/violett, Zuhause wärmer grün/türkis).
   - Aktivierung von `DeckLiveState` gekoppelt an die aktive Mac-Seite.

3. **Aktionen & Ausführung** — `WingDeck/Actions/DeckConfig.swift`, `WingDeck/Actions/ActionRunner.swift`
   - Neue Aktionstypen `media` (`playpause`, `next`, `previous`, `volumeup`, `volumedown`, `mute`), `system` (`lock`, `displaysleep`, `darkmode`, `micmute`, `screenshot`) und `timer` (Minuten).
   - Neue optionale Felder `group` und `icon` auf `DeckButton`, Standard-Gruppenableitung (`resolvedGroup`), Gruppierung `groupedButtons()` und neue neutrale Standardbelegung `DeckConfig.default`.
   - `ActionRunner`: Medientasten über `NSEvent.otherEvent` (`.systemDefined`, Subtype 8, `NX_KEYTYPE_*`), Systemaktionen (`pmset`, `osascript`, Tastenkürzel, reine `MicMuteToggle`-Logik) und Timer-Steuerung.

4. **Icon-Lader & Cache** — `WingDeck/Actions/DeckIconProvider.swift`
   - Echte App- und Finder-Icons über `NSWorkspace.shared.icon(forFile:)`, Unterstützung für eigenes `icon`-Feld (Bilddatei oder App-Name/Bundle-ID).
   - Google-freie Website-Favicons in Reihenfolge `apple-touch-icon.png` → `favicon.ico` mit lokalem Cache unter `~/Library/Application Support/WingDeck/icons/<host>` und Speicher-Cache; Fallback SF-Symbol.

5. **Live-Zustand (`DeckLiveState`)** — `WingDeck/Actions/DeckLiveState.swift`, `WingDeck/AppDelegate.swift`
   - Beobachtet Dunkelmodus (über CoreFoundation-Global-Preference), Mikrofon-Eingangslautstärke und Spotify (nur wenn Spotify läuft, inkl. Cover-Download) alle 2 s im Hintergrund, ausschließlich solange die Mac-Seite aktiv ist.
   - Countdown-Timer (`ActiveDeckTimer`, `DeckTimerFormat`) mit Abbruch beim erneuten Tippen sowie Ton „Glass“ und macOS-Mitteilung beim Ablauf.
   - Einbindung in `AppDelegate` (Umgebung für `DeckView`, sauberes Beenden, Aussetzen unter XCTest).

6. **Stream-Deck-UI & Demodaten** — `WingDeck/Widgets/Sections/ActionsSection.swift`, `WingDeck/Demo/DemoData.swift`
   - Breite Now-Playing-Karte ganz oben im Deck-Abschnitt (sichtbar, wenn Spotify läuft) mit Cover, Titel, Künstler und großen Transporttasten.
   - Gruppenkarten mit `DeckKeyLayout` (hochkant 4 Spalten, quer 6–8 Spalten, Tastengröße ≥ 76 pt) und quadratischen `DeckKey`-Tasten (Radius ≈ 22 %, dunkler Verlauf, Innenrand, echtes Logo oder weißes SF-Symbol auf farbigem Verlauf, Live-Zustände, Drück-/Erfolgs-/Fehler-Feedback).
   - Demodaten umgestellt auf `/System/Applications`-Apps (Safari, Musik, Kalender, Mail, Notizen, Terminal) plus Medien-, System-, Fokus- und Licht-Tasten sowie neutralen Demo-Now-Playing-Zustand.

7. **Tests** — `WingDeckTests/PagesAndDeckTests.swift`, `WingDeckTests/AgentTests.swift`, `WingDeckTests/DemoDataTests.swift`
   - Neue Swift-Testing-Suites für Seitenzuordnung, Hotkey-Reihenfolge, Wisch-Erkennung, Persistenz/Migration, alte → neue `deck.json`, neue Typen + `group`/`icon`, Gruppenableitung, Bedienungshilfen-Prüfung, Timer-Restzeitformat und Lebenszyklus, Favicon-Kandidaten-URLs, reine Mikro-Umschaltlogik, Spotify-Parser und Tasten-Raster.
   - Bestehende Tests in `AgentTests.swift` und `DemoDataTests.swift` an neue Hotkey-Reihenfolge und neue Demo-Belegung angepasst.

## Verifikation

Build und Testausführung wurden gemäß Vorgabe nicht im Terminal gestartet und erfolgen durch den Koordinator (`xcodebuild test`). Alle neuen und geänderten Dateien wurden manuell auf Swift-6-Kompatibilität (`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, `nonisolated` für reine Typen/Hintergrund-I/O, explizite Importe, kein Senden von `NSImage` über Actor-Grenzen) geprüft.
