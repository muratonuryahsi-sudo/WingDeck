# Abschnitt „Agenten“: wer arbeitet gerade woran

Stand: 13.12.2026 · Aufgabe G-016 · Branch `feature/agents` (baut auf `feature/widgets` auf)
Inspiration: [AgentDeck](https://github.com/puritysb/AgentDeck) (MIT). Nur Ideen übernommen, kein Code.

## Warum

Onur arbeitet mit mehreren KI-Agenten gleichzeitig: Claude Code als Koordinator, dazu Codex, Antigravity (agy) und
Copilot, oft von Claude per `sb-delegate` beauftragt, und Claude-Code-Subagenten. Er will auf dem Seitenbildschirm
sehen, **wer gerade woran arbeitet**: welches Tool, welches Modell, welche Stufe (Effort), welche Rolle/Aufgabe
(z. B. „QA finance logic review“, „research“), und wer auf ihn wartet.

## Ziele

- Neuer Abschnitt **„Agenten“** ganz oben im Feed (vor System), mit Eintrag in der schwebenden Leiste.
- Zeigt aktive und kürzlich beendete Sitzungen von **Claude Code, Codex, Antigravity, Copilot**.
- Unteragenten erscheinen eingerückt unter ihrer Elternsitzung (Baum).
- Je Sitzung: Tool (Farbe/Symbol), Projekt (Ordnername), Titel bzw. Rolle, Modell, Stufe, Zustand, aktuelle
  Tätigkeit (letzter Werkzeugaufruf o. Ä.), Laufzeit.
- Wartet eine Sitzung auf Onur, steht sie oben und ist orange markiert.
- Alles nur lesend, lokal, ohne Konfiguration der Tools zu ändern (keine Hooks installieren).

## Nicht-Ziele

- Anfragen der Agenten aus WingDeck genehmigen (später, eigene Aufgabe, sicherheitskritisch).
- „Session Island“ auf dem Hauptbildschirm (später).
- Inhalte von Gesprächen anzeigen, außer einer kurzen Tätigkeitszeile.

## Datenquellen (geprüft am 13.12.2026)

Alle Quellen nur lesen. SQLite-Dateien, die im WAL-Modus offen sind, nie direkt öffnen, sondern Datei samt
`-wal`/`-shm` in ein temporäres Verzeichnis kopieren und die Kopie lesen.

### Claude Code
- Sitzungen: `~/.claude/projects/<projekt-slug>/<session-id>.jsonl` (eine JSON-Zeile je Ereignis). Aktiv, wenn
  die Datei in den letzten 2 min geändert wurde. Modell aus `message.model` der letzten Assistant-Zeile. Projekt aus
  `cwd`. Titel: `custom-title.json` im Sitzungsordner `<session-id>/`, sonst erste Nutzerzeile gekürzt.
- Tätigkeit: letzter `tool_use` (Name + kurzer Parameter, z. B. `Bash: xcodebuild …`, `Edit: DeckView.swift`).
- Wartet: letzte Zeile ist eine Assistant-Antwort ohne offenen `tool_use` und die Datei ist seit > 20 s
  unverändert (Zug beendet) → „wartet auf dich“.
- Subagenten: `<session-id>/subagents/agent-*.meta.json` mit `description` (Rolle/Aufgabe), `agentType`, `model`,
  `pickedEffortModel`, `finished`; Verlauf in `agent-*.jsonl` (letzter Werkzeugaufruf, Aktivität per Änderungszeit).

### Codex
- `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`. Erste Zeile `session_meta` mit `cwd`, `originator`
  (`codex_exec` = per Kommandozeile/Delegation). Modell und Effort aus `turn_context`-Zeilen. Aktiv per
  Änderungszeit. Tätigkeit: letzter `function_call`/Befehl.

### Antigravity
- `~/.gemini/antigravity/conversation_summaries.db`, Tabelle `conversation_summaries`: `conversation_id`, `title`,
  `status` (`CASCADE_RUN_STATUS_RUNNING`/`…_IDLE`), `agent_name` (Rolle: z. B. `research`, `self`, `browser`),
  `parent_conversation_id`, `nesting_depth`, `not_fully_idle`, `step_count`, `last_modified_time`,
  `workspace_uris`.
- Modell: in `~/.gemini/antigravity/conversations/<id>.db`, Tabelle `gen_metadata`, Blob enthält Modellnamen wie
  `gemini-4-neon`, `gemini-4-hydrogen-tiered-xhigh` (Stufe steckt im Namen). Häufigsten Treffer per
  Regex `gemini-[a-z0-9.\-]+|claude-(opus|sonnet|haiku)-[0-9\-]+` nehmen; Anzeige: „Gemini 4 Neon“, Stufe „xhigh“.
- App, Kommandozeile (`agy`) und IDE haben je einen eigenen Ordner: `~/.gemini/antigravity`, `…/antigravity-cli`,
  `…/antigravity-ide`. Alle drei werden gelesen, doppelte Unterhaltungen zusammengeführt.
- Schrittprotokoll `brain/<id>/.system_generated/logs/transcript.jsonl`: Auftrag, Zustand und Werkzeugaufrufe.
  `thinking`, Antworten und Befehlsausgaben werden nie übernommen.
- **Nicht** `daemon/*.json` lesen (enthält ein Token).

### Copilot
- `~/.copilot/session-state/<id>/workspace.yaml` (`cwd`, `name` = Anfang des Auftrags, `client_name`) und
  `events.jsonl` (`session.start` mit `selectedModel`, Ereignisse mit `model`, `reasoningEffort`, Werkzeugaufrufe).
  Aktiv per Änderungszeit von `events.jsonl`.

### Delegation durch Claude (`sb-delegate`)
- Codex-, agy- und Copilot-Sitzungen, die `sb-delegate` startet, beginnen mit „Du bist ein delegierter Agent“ und
  enthalten die Aufgabendatei. Daraus Aufgabe lesen: Überschrift `# G-###: Titel`. Anzeige z. B.
  „Delegiert · G-015 Neues UI im Stil der Apple-Widgets“. Unter die Claude-Code-Sitzung desselben Projekts
  (gleicher Ordner oder Worktree-Geschwister) zur selben Zeit einhängen; sonst als eigene Wurzel.

## Darstellung

- Abschnittstitel „Agenten“, Untertitel z. B. „3 aktiv · 1 wartet“.
- Medium-Widget „Überblick“: Zähler aktiv / wartet / fertig (letzte Stunde) und je Tool ein farbiger Punkt.
  Farben: Claude Orange (#FF9F0A-ähnlich, Claude-Ton), Codex Weiß/Grau, Antigravity Blau, Copilot Violett.
- Darunter Sitzungskarten in voller Breite (Medium hochkant / zwei Spalten breit quer, Höhe nach Inhalt):
  Zeile 1: Tool-Symbol, Titel/Rolle, rechts Zustand-Kapsel (arbeitet · wartet · fertig) und Laufzeit.
  Zeile 2: Modell · Stufe · Projekt (grau). Zeile 3: Tätigkeit (eine Zeile, abgeschnitten mit „…“).
  Unteragenten eingerückt mit „↳“, kompakter.
- Beendete Sitzungen 10 min halbtransparent, danach ausgeblendet. Höchstens 8 Wurzeln; Rest „+ n weitere“.
- Tätigkeiten erscheinen als verständlicher Satz („Führt Tests aus“, „Liest README.md“) statt als Werkzeugname;
  die technische Kurzform steht klein darunter im Detailblatt (`AgentActivityPhrase`).
- Tippen öffnet Detailblatt: die letzten 15 Tätigkeiten der Sitzung (Zeit, Werkzeug, kurzer Parameter).
- Keine Daten: Platzhalter „Gerade arbeitet kein Agent“.

## Technik

- `WingDeck/Agents/`: `AgentModels.swift` (nonisolated: `AgentTool`, `AgentSession` mit id, tool, parentID, title,
  role, model, effort, project, state, activity, startedAt, updatedAt), je Quelle ein Leser
  (`ClaudeSessionReader`, `CodexSessionReader`, `AntigravitySessionReader`, `CopilotSessionReader`) mit reinen
  Parse-Funktionen, `AgentStore` (@Observable, scannt alle 3 s im Hintergrund, nur Dateien der letzten 24 h, liest
  von großen JSONL-Dateien nur das Ende, z. B. letzte 256 KB).
- Modellnamen hübsch machen: `ModelName.display("claude-opus-5-5") == "Opus 5.5"`, `gpt-6-luna` → „GPT-6 Luna“,
  `gemini-4-hydrogen-tiered-xhigh` → („Gemini 4 Hydrogen“, „xhigh“).
- Demomodus: feste Beispielsitzungen (neutrale Projekte/Rollen) inkl. Baum und wartender Sitzung.
- Datenschutz: nur Metadaten anzeigen; keine Prompts außer Titel/Rolle; nichts davon speichern oder ins Repo.

## Tests

Parser je Quelle mit kleinen synthetischen Beispielzeilen (keine echten Pfade/Inhalte), Zustandsermittlung
(arbeitet/wartet/fertig), Baumaufbau inkl. Delegationszuordnung, Modellnamen, Sortierung (wartet zuerst).
