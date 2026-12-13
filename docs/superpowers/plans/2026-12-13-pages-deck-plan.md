# Umsetzungsplan: Seiten Mac/Zuhause und Deck im Stream-Deck-Stil

Grundlage (verbindlich): `docs/superpowers/specs/2026-12-13-pages-deck-design.md`. Stil: bestehende Bausteine in
`WingDeck/Widgets/` (WidgetCard, WidgetGrid, WidgetPalette), Feed in `WingDeck/Views/DeckView.swift`.

## Regeln
- Swift 6, SwiftUI, macOS 27, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`: reine Typen `nonisolated`, Importe
  explizit, synchronisierte Ordner (Projektdatei nicht anfassen). Swift Testing.
- Kommentare/Texte Deutsch. Keine echten privaten Daten in Tests/Demo. Nicht committen.
- Bestehende Funktionen (alle Abschnitte, Detailblätter, Agenten, Hotkeys, Demomodus `-demo`) müssen erreichbar
  bleiben; alte deck.json-Dateien müssen weiter laden.

## Schritte
1. `DeckPage` (mac, home) mit Titel/Symbol und Abschnittszuordnung; `DeckSection.actions` heißt in der UI „Deck“.
   Reihenfolge für Hotkeys: Agenten, System, KI, Deck, Licht, Roborock, Strom. Speicherung `selectedDeckPage`.
2. `DeckView`: pro Seite eigener Feed; Leiste mit Segmentschalter + Chips der aktuellen Seite; Wischen und
   Übergang; Hintergrundtönung je Seite; Hotkeys wechseln die Seite.
3. `DeckConfig`: neue Typen `media`, `system`, `timer`; Felder `group`, `icon`; Gruppenableitung; neue neutrale
   Standardbelegung. `ActionRunner`: Medientasten (NSEvent systemDefined, subtype 8, NX_KEYTYPE_PLAY=16,
   NEXT=17, PREVIOUS=18, SOUND_UP=0, SOUND_DOWN=1, MUTE=7), System-Aktionen (osascript/pmset/Tasten), Timer.
4. `DeckIconProvider`: App-/Datei-Icons über NSWorkspace, Favicons (apple-touch-icon, favicon.ico) mit lokalem
   Cache unter Application Support/WingDeck/icons, Fallback SF-Symbol. Laden asynchron, Ergebnis gecacht im Speicher.
5. `DeckLiveState` (@Observable): Dunkelmodus, Mikro stumm, Spotify (läuft?, Titel, Künstler, Cover-URL,
   spielt?) alle 2 s im Hintergrund, nur solange die Mac-Seite aktiv ist; Timer-Zustand.
6. `ActionsSection` neu: Now-Playing-Karte, Gruppenkarten mit Stream-Deck-Tasten (`DeckKey`-View) inkl. Live-
   Zustand, Drück-/Fehler-/Erfolgs-Feedback. Demodaten anpassen.
7. Tests laut Spec. Kurzbericht `docs/superpowers/plans/2026-12-13-pages-deck-bericht.md`.
