# Umsetzungsplan: WingDeck im Stil der Apple-Widgets

Grundlage: `docs/superpowers/specs/2026-12-13-widget-redesign-design.md` (zuerst lesen, sie ist verbindlich).
Optisches Vorbild: `docs/superpowers/specs/widgets-feed-mockup.html` (im Browser öffnen; Maße, Farben, Typografie).

## Regeln für die Umsetzung

- Swift 6, SwiftUI, macOS 27, Xcode 27.2. `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`: reine Typen `nonisolated`.
  MemberImportVisibility ist an: Importe explizit (`import Charts` usw.). Projekt nutzt synchronisierte Ordner, neue
  Dateien werden automatisch aufgenommen; die Projektdatei nicht anfassen.
- Tests mit Swift Testing (`@Test`, `#expect`) in `WingDeckTests/`. Reine Logik testen (Raster, Abschnitt aus
  Scrollposition, Hotkey-Zuordnung, Formate, Demodaten).
- Build und Tests nach jeder Phase:
  `xcodebuild -project WingDeck.xcodeproj -scheme WingDeck -destination 'platform=macOS' -derivedDataPath /private/tmp/claude-501/s/659191178900/scratchpad/dd-widgets -only-testing:WingDeckTests test`
  Keine Warnungen neu einführen.
- Code-Kommentare, UI-Texte und Commit-Nachrichten auf Deutsch. Commits klein, je Phase mindestens einer.
  **Keine** `Co-Authored-By`-Zeilen, keine Hinweise auf KI-Werkzeuge in Commits. Nicht pushen, keinen PR öffnen.
- Keine privaten Daten ins Repo (keine echten IPs, Geräte-IDs, Raumnamen, Schlüssel). Demodaten neutral.
- Bestehende Stores (`PlugStore`, `RobotStore`, `LightController`, `UsageStore`, `SystemStatsProvider`,
  `DeckConfigStore`, `ActionRunner`) und Helfer bleiben in ihrer Logik erhalten; nur die Darstellung wird neu.
- Bestehende Funktionen dürfen nicht verloren gehen (siehe Spec „Details per Tippen“).

## Phase 1: Gerüst

1. `WingDeck/Widgets/WidgetLayout.swift` (nonisolated): `WidgetSize` (.small, .medium, .large),
   `WidgetGrid` berechnet aus Fensterbreite und Ausrichtung Spaltenzahl (quer 4, hochkant 2), Rand, Abstand,
   Spaltenbreite, Frame je Größe, Eckenradius (≈ 11 % der Spaltenbreite). Hochkant: Medium = volle Breite.
   Tests.
2. `WingDeck/Widgets/WidgetCard.swift`: Container mit Stil `.plain` (#1C1C1E), `.tinted(Color)` (Verlauf),
   `.light` (fast weiß, dunkle Schrift); kontinuierliche Ecken; Innenabstand 16. Bausteine:
   `WidgetLabel` (Symbol + 13 pt semibold), `BigValue` (44 pt SF Rounded semibold + graue Einheit),
   `RingGauge`, `AreaLineChart`, `WidgetBarChart` (Swift Charts oder Shapes), `WidgetListRow`, `CapsuleButton`,
   `Chip`, `VerticalLevelSlider`, `WidgetPlaceholder` („–“ + Ursache).
3. `WingDeck/Widgets/DeckSection.swift`: ersetzt `DeckPage` (gleiche sechs Fälle, deutsche Titel: System, Strom,
   Roborock, Licht, KI, Aktionen; Reihenfolge wie hier). Gemerkter Abschnitt unter dem bisherigen UserDefaults-Key
   „selectedPage“ (alte Rohwerte Actions/Light/AI auf neue Fälle abbilden). Funktion „Abschnitt aus
   Scrollposition“ (nonisolated, testbar). Tests.
4. `DeckView` neu: Hintergrund-Verlauf (Spec „Rahmen“), vertikale `ScrollView` mit Abschnitten (Titel 24 pt fett +
   Untertitel), schwebende Kapsel-Leiste oben (`ultraThinMaterial`, aktiver Eintrag weiß), Tippen scrollt animiert
   (`ScrollViewReader`/`scrollPosition`), Leiste folgt dem Scrollen.
5. Pager entfernen: `PagerModel`, `SwipePager`, `PagerOffset`, `PagerMath` und ihre Tests (PolishTests nur die
   Pager-Teile). Hotkeys ⌃⌥⌘1–6 scrollen zum Abschnitt.
6. Kopfzeile entfernen; „Nächster Bildschirm“, „Bildschirm füllen“, „Immer oben“ in die Einstellungen (Tab
   „Allgemein“), Tastenkürzel bleiben.
7. Vorläufig je Abschnitt ein Platzhalter-Widget, damit die App baut. Build + Tests, Commit.

## Phase 2: Abschnitte

Pro Abschnitt eine Datei `WingDeck/Widgets/Sections/<Name>Section.swift` mit den Widgets aus der Spec-Tabelle.
Sichtbarkeit: Licht und KI laden, wenn ihr Abschnitt sichtbar wird (`onScrollVisibilityChange`).

1. System: Ringpuffer (60 Werte) für Download-Rate im Store oder einem kleinen ViewModel; Widgets Auslastung,
   Netzwerk, Prozesse. Test für Ringpuffer.
2. Strom: Jetzt (tinted grün), Letzte 7 Tage (Summe `days` aller Steckdosen × Preis, nonisolated Funktion + Test),
   Geräte.
3. Roborock: `RobotCleanPlan` in `RobotStore` verschieben (Widget-Chips und Detail teilen sie); Status-Widget mit
   Starten (Bestätigung), Pause, Station; Wartung; Räume-Chips.
4. Licht: Lampe (Tippen schaltet), Szenen, Helligkeit (vertikaler Regler).
5. KI: Ringe je Tool (verbleibend), Reset-Zeit.
6. Aktionen: Kurzbefehle-Stil, je vier Buttons pro Medium-Widget aus `DeckConfigStore`, Ausführung über
   `ActionRunner`; Hinweis auf Bedienungshilfen-Recht wie heute.
7. Build + Tests, Commit pro Abschnitt.

## Phase 3: Detailblätter und Bestätigungen

1. `WingDeck/Widgets/DetailSheet.swift`: eigenes Overlay (abgedunkelt, Glas-Panel, X und Tippen daneben schließt),
   da das Fenster nicht aktivierend ist.
2. Inhalte: die bisherigen Seiten (`PlugsPageView`, `RobotPageView`, `LightPageView`, `UsagePageView`,
   `SystemPageView`) im neuen Stil als Detailinhalte weiterverwenden bzw. umbauen; nichts geht verloren.
3. Bestätigungen (Steckdose schalten, Reinigung starten) als iOS-Alert-artiges Overlay.
4. Build + Tests, Commit.

## Phase 4: Demomodus

1. Startargument `-demo`: Stores liefern feste neutrale Beispieldaten, keine Helfer, kein Netzwerk.
   Demodaten in `WingDeck/Demo/DemoData.swift`. Test: Demodaten vollständig.
2. Build + Tests, Commit.

## Abschluss

Kurzen Bericht nach `docs/superpowers/plans/2026-12-13-widget-redesign-bericht.md`: was erledigt ist, was offen
blieb, bekannte Schwächen. Nicht pushen.
