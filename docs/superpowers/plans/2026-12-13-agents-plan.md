# Umsetzungsplan: Abschnitt „Agenten“

Grundlage (verbindlich): `docs/superpowers/specs/2026-12-13-agents-design.md`. Bestehender Widget-Stil:
`docs/superpowers/specs/2026-12-13-widget-redesign-design.md`, Bausteine in `WingDeck/Widgets/`.

## Regeln

- Swift 6, SwiftUI, macOS 27. `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`: reine Typen und Parser `nonisolated`.
  Importe explizit (MemberImportVisibility). Synchronisierte Ordner: Projektdatei nicht anfassen.
- Tests mit Swift Testing in `WingDeckTests/AgentTests.swift`, nur synthetische Beispieldaten (keine echten Pfade,
  Prompts, Namen).
- Code-Kommentare und UI-Texte Deutsch. Nichts committen, nichts pushen (das macht der Koordinator).
- Nur lesen aus den Agent-Verzeichnissen; nie `~/.gemini/antigravity/daemon/*.json` lesen; SQLite nur über Kopie
  (Datei + `-wal` + `-shm` in ein Temp-Verzeichnis).
- Dateizugriffe im Hintergrund (Task.detached oder eigener Actor), UI-Updates auf dem MainActor.

## Schritte

1. `WingDeck/Agents/AgentModels.swift`: `AgentTool` (claude, codex, antigravity, copilot; Titel, SF-Symbol, Farbe),
   `AgentState` (working, waiting, finished), `AgentActivity` (Zeit, Werkzeug, Kurztext), `AgentSession`
   (Felder laut Spec), `ModelName.display(_:) -> (name: String, effort: String?)`, Baumaufbau
   `AgentTree.build(_ sessions:) -> [AgentNode]` inkl. Delegationszuordnung und Sortierung (wartet zuerst, dann
   arbeitet, dann fertig; innerhalb nach updatedAt absteigend).
2. Leser je Quelle in `WingDeck/Agents/Readers/` mit reinen Parse-Funktionen (String/Data rein, Modelle raus) und
   dünner Dateisystem-Schicht: `ClaudeSessionReader`, `CodexSessionReader`, `AntigravitySessionReader`,
   `CopilotSessionReader`. JSONL nur das Ende lesen (letzte 256 KB). Nur Dateien der letzten 24 h.
3. `WingDeck/Agents/AgentStore.swift`: @Observable, `start()`/`stop()`, Scan alle 3 s im Hintergrund, Demomodus mit
   festen Beispielsitzungen (in `WingDeck/Demo/DemoData.swift` ergänzen). In `AppDelegate` wie die anderen Stores
   anlegen, starten (nicht in Tests), als Environment weitergeben (auch Settings-Szene, falls nötig).
4. `WingDeck/Widgets/Sections/AgentsSection.swift`: Überblick-Widget + Sitzungskarten laut Spec, Detailblatt mit
   den letzten 15 Tätigkeiten (bestehendes `DetailSheet` nutzen). `DeckSection` um `.agents` („Agenten“, Symbol
   `person.3.sequence.fill` o. Ä.) als ersten Abschnitt erweitern; Hotkeys verschieben sich (1 = Agenten),
   gemerkter Abschnitt bleibt kompatibel.
5. Tests: Parser je Quelle, Zustände, Baum/Delegation, ModelName, Sortierung, DeckSection-Reihenfolge.
6. Kurzbericht nach `docs/superpowers/plans/2026-12-13-agents-bericht.md`.
