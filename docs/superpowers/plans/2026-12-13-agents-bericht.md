# Umsetzungsbericht: Abschnitt „Agenten“

Stand: 13.12.2026 · Aufgabe G-016 · Branch `feature/agents`

## Was erledigt ist

Alle Schritte aus `docs/superpowers/plans/2026-12-13-agents-plan.md` wurden gemäß `docs/superpowers/specs/2026-12-13-agents-design.md` umgesetzt:

1. **Modelle, Modellnamen & Baumaufbau** (`WingDeck/Agents/AgentModels.swift`, alle reinen Typen `nonisolated` + `Sendable`):
   - `AgentTool` (`claude`, `codex`, `antigravity`, `copilot` mit Titel, Kurzname, SF-Symbol und Werkzeugfarbe laut Spec).
   - `AgentState` (`waiting`, `working`, `finished` mit Sortierreihenfolge, Kurz-/Detailtext und Farbe).
   - `AgentActivity`, `AgentSession`, `AgentNode`, `AgentOverview`.
   - `ModelName.display(_:) -> (name: String, effort: String?)` für Claude-, GPT-/Codex- und Gemini-Namen inkl. Effort-Extraktion (z. B. `claude-opus-5-5` → „Opus 5.5“, `gpt-6-luna` → „GPT-6 Luna“, `gemini-4-hydrogen-tiered-xhigh` → „Gemini 4 Hydrogen“ / `xhigh`).
   - `DelegationParser` zur Erkennung von `sb-delegate`-Aufträgen („Du bist ein delegierter Agent“ + `# G-###: Titel`).
   - `AgentTree.build(_:)` inkl. direkter `parentID`-Hierarchie, Delegationszuordnung unter passende Claude-Wurzeln (gleicher Ordner oder Worktree-Geschwister, zeitliche Überschneidung), Zyklusschutz, Sortierung (`wartet` → `arbeitet` → `fertig`, innerhalb nach `updatedAt` absteigend), 10-Minuten-Sichtbarkeitsfilter (`visibleNodes`) und 1-Stunden-Übersicht (`overview`).

2. **Quellenleser** (`WingDeck/Agents/Readers/`):
   - `ReaderSupport.swift`: `TailFileReader` (nur letzte 256 KB + Kopf 32 KB), `AgentDateParser` (ISO-8601 inkl. Mikrosekunden, Unix s/ms/µs/ns), `AgentText` (Kürzung, Projektname, kurze Tool-Parameter) und `SQLiteCopy` (kopiert SQLite-Datei inkl. `-wal` und `-shm` in ein temporäres Verzeichnis, löscht nach dem Lesen).
   - `ClaudeSessionReader.swift`: JSONL-Parser für `~/.claude/projects/<slug>/<session-id>.jsonl`, `custom-title.json`, Wartezustand (> 20 s nach Assistant-Antwort ohne offenen `tool_use`, aktiv ≤ 2 min), letzte 15 `tool_use`-Tätigkeiten sowie Subagenten aus `<session-id>/subagents/agent-*.meta.json` + `agent-*.jsonl`.
   - `CodexSessionReader.swift`: JSONL-Parser für `~/.codex/sessions/**/rollout-*.jsonl` (`session_meta`, `turn_context`, `function_call`/Befehle, `sb-delegate`-Erkennung).
   - `AntigravitySessionReader.swift`: SQLite-Leser (ausschließlich über `SQLiteCopy`) für `conversation_summaries.db` und `conversations/<id>.db` (`gen_metadata`, häufigster Modell-Treffer per Regex). `daemon/*.json` wird niemals gelesen.
   - `CopilotSessionReader.swift`: Parser für `~/.copilot/session-state/<id>/workspace.yaml` und `events.jsonl` (`session.start`, `model`, `reasoningEffort`, Werkzeugaufrufe, `session.idle`, `sb-delegate`-Erkennung).
   - Alle Scanner berücksichtigen nur Dateien/Einträge der letzten 24 Stunden und arbeiten rein lesend.

3. **Store, Demodaten & App-Anbindung**:
   - `WingDeck/Agents/AgentStore.swift`: `@Observable`, `start()`/`stop()`, Hintergrund-Scan alle 3 s via `Task.detached(priority: .utility)`, UI-Update auf dem `MainActor`, Demomodus mit festem Referenzzeitpunkt.
   - `WingDeck/Demo/DemoData.swift`: neutrale Beispielsitzungen (`DemoData.agentSessions(now:)`) inkl. wartender Sitzung, Claude-Subagent, delegierter Codex-Sitzung, Antigravity-Sitzung und kürzlich beendeter Copilot-Sitzung; in `DemoData.apply(...)` eingebunden.
   - `WingDeck/AppDelegate.swift` & `WingDeck/WingDeckApp.swift`: `AgentStore` angelegt, als Environment an `DeckView` und `SettingsView` übergeben, im Normalbetrieb (außerhalb von Tests) gestartet, beim Beenden gestoppt, Hotkey-Liste auf `1…7` erweitert.

4. **UI & Navigation**:
   - `WingDeck/Widgets/DeckSection.swift`: `.agents` („Agenten“, Symbol `person.3.sequence.fill`) als erster Abschnitt ergänzt; Hotkeys `1…7` (`1 = Agenten`), bisherige gespeicherte Abschnittsnamen bleiben kompatibel.
   - `WingDeck/Widgets/Sections/AgentsSection.swift`: Medium-Widget „Überblick“ (Zähler aktiv / wartet / fertig letzte Std + farbige Tool-Punkte), Sitzungskarten in 2-Spalten-/Vollbreite mit dynamischer Höhe, orangener Hervorhebung für wartende Sitzungen, halbtransparenten beendeten Sitzungen (10 min), eingerückten Unteragenten (`↳`), Limit auf 8 Wurzeln (`+ n weitere`), Leerzustand „Gerade arbeitet kein Agent“ sowie `AgentSessionDetailView` für das `DetailSheet` mit den letzten 15 Tätigkeiten.
   - `WingDeck/Views/DeckView.swift`: Abschnitt „Agenten“ ganz oben eingebunden, Untertitel aus `AgentStore.overview()`, Detailblatt pro getippter Sitzung (inkl. Unteragenten) über das bestehende `DetailSheet`.

5. **Tests**:
   - `WingDeckTests/AgentTests.swift`: Swift-Testing-Suites für `ModelName`, alle vier Reader (inkl. synthetischem SQLite-Kopie-Test für Antigravity), Zustände, Baumaufbau/Delegation, Sortierung, 10-Minuten-/1-Stunden-Logik und `DeckSection`-Reihenfolge (ausschließlich synthetische Daten).
   - `WingDeckTests/PolishTests.swift` und `WingDeckTests/DemoDataTests.swift` an den neuen ersten Abschnitt `.agents` und `DemoData.apply(agents:...)` angepasst.

## Verifikation & Offene Punkte

- **Build & Tests**: Auftragsgemäß wurden keine Terminalbefehle ausgeführt und nichts committet; Build und `xcodebuild test` erfolgen durch den Koordinator.
- **Tastenkürzel-Beschreibung in den Einstellungen**: Falls `GlobalHotKeys.descriptions` einen festen Text wie `⌃⌥⌘1–6` statt einer dynamischen Ableitung aus `DeckSection.allCases` enthält, sollte dieser vom Koordinator auf `⌃⌥⌘1–7` geprüft werden (die Datei war ohne Verzeichnisauflistung nicht lokalisierbar).
- **Antigravity `conversations/<id>.db`**: Das Modell wird per `SELECT * FROM gen_metadata` spaltenunabhängig aus allen BLOB-/TEXT-Spalten extrahiert; echte Stichproben gegen die lokale Datenbank beim Praxistest prüfen.
- **Projektdatei**: `WingDeck.xcodeproj` blieb unberührt (synchronisierte Ordner).
