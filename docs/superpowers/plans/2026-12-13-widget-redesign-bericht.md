# Umsetzungsbericht: WingDeck im Stil der Apple-Widgets

Stand: 13.12.2026 · Branch `feature/widgets`

## Was erledigt ist

Alle vier Phasen aus `docs/superpowers/plans/2026-12-13-widget-redesign-plan.md` wurden anhand der Spec `docs/superpowers/specs/2026-12-13-widget-redesign-design.md` und des Mockups `docs/superpowers/specs/widgets-feed-mockup.html` vollständig umgesetzt, nach jeder Phase gebaut, getestet und lokal auf Deutsch committet.

### Phase 1: Gerüst (`0e8ca26`)
- **`WingDeck/Widgets/WidgetLayout.swift`** (`nonisolated`): `WidgetSize` (`.small`, `.medium`, `.large`) und `WidgetGrid` (quer 4 Spalten / Rand 40 pt / Abstand 20 pt, hochkant 2 Spalten / Rand 24 pt / Abstand 16 pt, Medium im Hochformat volle Breite, Eckenradius ≈ 11 % der Spaltenbreite).
- **`WingDeck/Widgets/WidgetCard.swift`**: Einheitliche `WidgetCard` mit Stilen `.plain` (`#1C1C1E`), `.elevated`, `.tinted(Color)`, `.light` und `.clear`, kontinuierliche Ecken, Innenabstand 16 pt sowie alle wiederverwendbaren Bausteine (`WidgetLabel`, `BigValue`, `RingGauge`, `AreaLineChart`, `WidgetBarChart`, `WidgetListRow`, `CapsuleButton`, `Chip`, `VerticalLevelSlider`, `WidgetPlaceholder`, `WidgetSectionNotice`, `WidgetPalette`).
- **`WingDeck/Widgets/DeckSection.swift`**: Ersetzt `DeckPage` mit den sechs Abschnitten in neuer Reihenfolge (`System`, `Strom`, `Roborock`, `Licht`, `KI`, `Aktionen`), Persistenz unter `"selectedPage"` inklusive Legacy-Abbildung (`Actions` / `Light` / `AI`), Hotkey-Zuordnung (`1…6`), reiner `nonisolated`-Funktion `DeckSection.activeSection(positions:threshold:isAtBottom:)` und `DeckNavigation`.
- **`WingDeck/Views/DeckView.swift`**: Dunkler statischer Hintergrund-Verlauf, vertikaler Feed, schwebende Glas-Kapsel-Leiste (`ultraThinMaterial`, aktiver Eintrag weiß), animiertes Springen per Tippen und Hotkeys `⌃⌥⌘1–6`, Scroll-Nachverfolgung.
- **Pager entfernt**: `PagerModel`, `SwipePager`, `PagerOffset`, `PagerMath` und zugehörige Tests restlos entfernt.
- **Kopfzeile & Einstellungen**: Kopfzeile entfernt; „Nächster Bildschirm“, „Bildschirm füllen“ und „Immer oben“ in `SettingsView` (Tab „Allgemein“) und deutsche Menüs in `WingDeckApp` übernommen; Tastenkürzel bleiben aktiv.

### Phase 2: Abschnitte (`a57afc3`)
- **System** (`WingDeck/Widgets/Sections/SystemSection.swift`, `SystemMath.swift`, `SystemStatsProvider.swift`): `SampleRingBuffer` (60 Download-Messwerte) + `RateFormat`; Medium „Auslastung“ (4 Ringe: CPU ohne Temperatur, Speicher, SSD, Akku), Small „Netzwerk“ (Rate + Upload + Linienchart), Small „Prozesse“ (Top 4).
- **Strom** (`WingDeck/Widgets/Sections/PowerSection.swift`, `PlugModels.swift`): `PlugMath.lastSevenDaysCosts` (Summe `days` aller Steckdosen × Preis) + Durchschnitt; Small tinted grün „Jetzt“ (Watt, heute €, Monat ≈ €), Medium „Letzte 7 Tage“ (Balkenchart in €), Small „Geräte“ (Watt/Status je Steckdose).
- **Roborock** (`WingDeck/Widgets/Sections/RobotSection.swift`, `RobotModels.swift`, `RobotStore.swift`): `RobotCleanPlan` in `RobotStore` verschoben (Widget-Chips und Detailblatt teilen dieselbe Auswahl); Medium Status (Zustand, Akku, letzte Reinigung, Ring, Buttons Starten/Pause/Station), Small „Wartung“ (fällige Teile), Small „Räume“ (umbrochene Raum-Chips + `+N`).
- **Licht** (`WingDeck/Widgets/Sections/LightSection.swift`): Sichtbarkeits-Laden via `onScrollVisibilityChange`; Small „Lampe“ (`.light`/`.plain`, Ein/Aus per Tippen, Detail-Button), Medium „Szenen“ (4 Verlauf-Kacheln aus Favoriten/Voreinstellungen/Szenen), Small „Helligkeit“ (vertikaler Kontrollzentrum-Regler).
- **KI** (`WingDeck/Widgets/Sections/UsageSection.swift`): Sichtbarkeits-Laden via `onScrollVisibilityChange`; ein oder mehrere Medium-Widgets mit bis zu 4 `RingGauge`s (verbleibend + Reset-Countdown).
- **Aktionen** (`WingDeck/Widgets/Sections/ActionsSection.swift`): Kurzbefehle-Stil (je 4 farbige Verlauf-Kacheln pro Medium-Widget aus `DeckConfigStore`, Ausführung via `ActionRunner`), Bedienungshilfen-Hinweis wie bisher, dazu „deck.json bearbeiten“ und „Neu laden“.

### Phase 3: Detailblätter und Bestätigungen (`616a702`)
- **`WingDeck/Widgets/DetailSheet.swift`**: Eigenes Glas-Overlay (`DetailSheet`), schließt per X-Button, Tippen daneben und Escape; iOS-Alert-artiges Bestätigungs-Overlay (`AlertConfirmOverlay`) sowie Eingabe-Overlay (`SavePresetOverlay`).
- **Detailinhalte**: `SystemPageView` (vollständig auf Deutsch, bis zu 12 Prozesse und alle Laufwerke), `PlugsPageView` (alle Steckdosen, Schalter mit Sicherheitsabfrage, Kosten, 30-Tage-Chart), `RobotPageView` (geteilter Reinigungsplan, Verbrauchsteile, Gesamtwerte, Verlauf), `LightPageView` (Helligkeit, Weißton, Farbe, Segmentring, Voreinstellungen, alle Govee-Szenen mit Suche & Favoriten) und `UsagePageView` (alle Zähler + Aktualisieren) im neuen dunklen Glas-/Widget-Stil überarbeitet; ungenutzte `ActionsPageView.swift` entfernt.

### Phase 4: Demomodus (`c3b420b`)
- **`WingDeck/Demo/DemoData.swift`**: Startargument `-demo` (`DemoMode.isEnabled()`), neutrale Beispieldaten für alle sechs Bereiche (keine echten IPs, Schlüssel, Geräte-IDs oder privaten Raumnamen).
- **Store-Integration**: `SystemStatsProvider`, `PlugStore`, `RobotStore`, `LightController`, `UsageStore`, `DeckConfigStore` und `AppDelegate` schalten im Demomodus Helfer, Netzwerk, Dateiwächter und Systemabfragen ab und liefern feste Beispieldaten.

### Abschließendes Spec-Review und Nachbesserungen (`016de49`)
Ein unabhängiges Review des gesamten Branches gegen Spec, Plan und Mockup fand drei kritische, sechs wichtige und sechs kleinere Punkte; alle funktionalen und gestalterischen Befunde wurden direkt behoben:
1. **Schwebende Leiste im Hochformat**: `floatingBar` nutzt nun `ViewThatFits` mit regulärer Größe, kompakter Stufe (`13 pt`, `9 pt` Padding) und horizontalem Scroll-Fallback für sehr schmale Fenster — kein Abschneiden auf ZOWIE (540 pt) mehr.
2. **Vollständige `-demo`-Isolation**: `LightController` prüft im Demomodus keinen Schlüsselbund im `init`; `SettingsView` liest im Demomodus weder Schlüsselbund noch `~/.claude/settings.json`; `ActionRunner` führt im Demomodus keine realen Apps, Skripte oder Govee-UDP-Befehle aus; „deck.json bearbeiten“ ist deaktiviert; `DeckNavigation` schreibt nicht in `UserDefaults`; `LegacyMigration` läuft nicht im Demomodus.
3. **Swift-6-Actor-Isolation**: `UsageStore.Source` als `nonisolated struct Source: Identifiable, Sendable` markiert.
4. **Globale Modals über `DetailSheet`**: `ModalPresenter` hebt `AlertConfirmOverlay` (Steckdosen-Schalten, Roborock-Start) und `SavePresetOverlay` (mit eigenem Escape-Handler) in `DeckView` über `DetailSheet`, sodass kein abgeschnittener dunkler Rahmen mehr im Detailpanel entsteht und Escape immer zuerst das Modal schließt.
5. **Keine falschen „Veraltet“-Hinweise im Demomodus**: `isStale`-Prüfung in Strom- und Roborock-Sections/Detailblättern im Demomodus deaktiviert.
6. **Präzise `isAtBottom`-Erkennung & `VStack`**: `DeckView` prüft das Scroll-Ende exakt über `geo.visibleRect.maxY >= geo.contentSize.height - 20` und nutzt `VStack` statt `LazyVStack`, damit alle 6 Abschnittsköpfe sofort vermessen werden.
7. **Touch-Interaktionen & Typografie**: Deaktivierte Roborock-Buttons fangen Tipps ab (kein versehentliches Öffnen des Detailblatts); Licht-Detailbutton auf 38×38 pt vergrößert; Favoriten-Stern in `SceneTile` als eigener Button; `VerticalLevelSlider` schaltet Textkontrast nach Pixelhöhe (`fillHeight > 26`); `.layoutPriority(1)` auf Werte in `WidgetListRow`; `de_DE`-Locale für V/A in `PlugsPageView`; konservativeres Raum-Chip-Limit in `RobotSection`; Hotkeys `⌃⌥⌘1–6` schließen offene Detailblätter.

## Verifikation

- **Build & Tests** (`xcodebuild -project WingDeck.xcodeproj -scheme WingDeck -destination 'platform=macOS' -derivedDataPath /private/tmp/claude-501/s/659191178900/scratchpad/dd-widgets -only-testing:WingDeckTests test`):
  - **103 Tests in 33 Suites bestanden** (`** TEST SUCCEEDED **`)
  - **0 neue Swift-Compiler-Warnungen**
- **Projektdatei**: `WingDeck.xcodeproj` blieb unberührt (Folder-Sync).
- **Git**: 5 lokale Commits auf `feature/widgets`, nicht gepusht, kein PR geöffnet.

## Was offen blieb / bekannte Schwächen

- **Praxistest auf realer Hardware**: Genaue Abstände, Schriftgrößen und Scrollgefühl auf dem echten iPad via Sidecar (1324×993) sowie hochkant auf dem ZOWIE-Monitor stehen noch aus (wie in der Spec unter „Offen für die Umsetzung“ vermerkt).
- **README-Screenshots**: Können nun direkt mit `-demo` im Quer- und Hochformat erstellt werden (eigene Aufgabe G-014).
- **System-Untertitel im Normalbetrieb**: Zeigt im Live-Betrieb neutral `"Mac"` (im Demomodus `"MacBook Air"`), da bewusst kein potenziell privater Hostname ausgelesen wird.
- **Unveränderte Alt-Testfixtures**: In bereits vor diesem Branch existierenden Tests (`GoveeTests.swift`, `PlugTests.swift`, `WingDeckTests.swift`) stehen noch ältere Beispielnamen; alle neuen Dateien und Demodaten sind vollständig neutral.
