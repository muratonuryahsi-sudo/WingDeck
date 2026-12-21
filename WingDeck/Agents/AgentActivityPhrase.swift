//
//  AgentActivityPhrase.swift
//  WingDeck
//
//  Übersetzt technische Werkzeugaufrufe („Bash: swift test“, „view_file“) in verständliche Sätze
//  („Führt Tests aus“, „Liest README.md“). Gilt für alle Agenten-Leser gleichermaßen.
//

import Foundation

/// Verständliche Beschreibung eines Werkzeugaufrufs.
nonisolated struct AgentActivityPhrase: Equatable, Hashable, Sendable {
    /// Satz für Menschen, z. B. „Bearbeitet Main.swift“.
    let headline: String
    /// Kurze Erklärung, die der Agent selbst mitgibt (z. B. `description` bei Claude, `toolSummary` bei Antigravity).
    var note: String? = nil
    /// SF-Symbol passend zur Art der Tätigkeit.
    let symbol: String

    /// Beschreibt einen Werkzeugaufruf. Zeigt nie ganze Befehle, Suchbegriffe oder Prompts.
    static func describe(tool rawTool: String, input: [String: Any] = [:]) -> AgentActivityPhrase {
        let values = Dictionary(input.map { (normalize($0.key), $0.value) }, uniquingKeysWith: { first, _ in first })
        func text(_ keys: String...) -> String? {
            for key in keys {
                if let value = values[key] as? String, !AgentText.cleanLine(value).isEmpty { return value }
            }
            return nil
        }
        func fileName() -> String? {
            text("filepath", "absolutepath", "targetfile", "notebookpath", "path", "directorypath").map {
                let name = URL(fileURLWithPath: $0).lastPathComponent
                return AgentText.truncate(name.isEmpty ? $0 : name, maxLength: 48)
            }
        }
        func file(_ verb: String, _ fallback: String, _ symbol: String) -> AgentActivityPhrase {
            AgentActivityPhrase(headline: "\(verb) \(fileName() ?? fallback)", symbol: symbol)
        }
        let note = text("description", "toolsummary", "toolaction", "intent")
            .map { AgentText.truncate($0, maxLength: 80) }

        if rawTool.hasPrefix("mcp__") { return mcp(rawTool) }

        // „functions.exec_command“ → „execcommand“
        let name = normalize(rawTool.split(separator: ".").last.map(String.init) ?? rawTool)
        switch name {
        case "edit", "multiedit", "notebookedit", "patch", "applypatch", "editfile", "replacefilecontent",
             "multireplacefilecontent", "strreplace", "strreplaceeditor":
            return file("Bearbeitet", "Dateien", "pencil")
        case "write", "create", "writefile", "writetofile", "createfile":
            return file("Schreibt", "eine Datei", "square.and.pencil")
        case "read", "view", "viewfile", "readfile":
            return file("Liest", "eine Datei", "doc.text")
        case "viewimage":
            return file("Sieht sich an:", "ein Bild", "photo")
        case "ls", "listdir", "listdirectory":
            return file("Sieht sich an: Ordner", "des Projekts", "folder")
        case "grep", "grepsearch", "rg", "search", "codebasesearch":
            return .init(headline: "Durchsucht den Code", symbol: "magnifyingglass")
        case "glob", "findbyname", "filesearch":
            return .init(headline: "Sucht passende Dateien", symbol: "magnifyingglass")
        case "websearch", "searchweb":
            return .init(headline: "Sucht im Web", symbol: "globe")
        case "webfetch", "readurlcontent", "fetch", "openbrowserurl":
            let host = text("url").flatMap(URL.init(string:))?.host()
            return .init(headline: host.map { "Liest die Webseite \($0)" } ?? "Liest eine Webseite", symbol: "globe")
        case "browsersubagent":
            return .init(headline: "Bedient den Browser", symbol: "globe")
        case "bash", "shell", "exec", "execcommand", "shellcommand", "localshellcall", "runcommand", "powershell",
             "runinterminal":
            var phrase = command(in: values)
            phrase.note = note
            return phrase
        case "writestdin", "readbash", "writebash", "bashoutput", "commandstatus", "taskoutput", "monitor":
            return .init(headline: "Beobachtet einen laufenden Befehl", symbol: "hourglass")
        case "stopbash", "killshell", "taskstop":
            return .init(headline: "Beendet einen laufenden Befehl", symbol: "stop.circle")
        case "wait", "sleep", "schedule", "schedulewakeup":
            return .init(headline: "Wartet auf ein Ergebnis", symbol: "hourglass")
        case "task", "agent", "invokesubagent", "spawnagent", "runsubagent":
            return .init(headline: "Beauftragt einen Unteragenten", note: note, symbol: "person.2")
        case "definesubagent":
            return .init(headline: "Bereitet einen Unteragenten vor", note: note, symbol: "person.2")
        case "sendmessage", "sendinput":
            return .init(headline: "Schreibt einem anderen Agenten", symbol: "bubble.left.and.bubble.right")
        case "todowrite", "updateplan", "taskcreate", "taskupdate", "tasklist", "taskget", "managetask",
             "updatetodo", "updatesteps", "taskboundary":
            return .init(headline: "Aktualisiert die Aufgabenliste", symbol: "checklist")
        case "enterplanmode":
            return .init(headline: "Plant das Vorgehen", symbol: "list.clipboard")
        case "exitplanmode":
            return .init(headline: "Legt dir einen Plan vor", symbol: "list.clipboard")
        case "reportintent", "updatefocus":
            return .init(headline: "Beginnt den nächsten Schritt", note: note, symbol: "arrow.right.circle")
        case "taskcomplete":
            return .init(headline: "Schließt die Aufgabe ab", symbol: "checkmark.circle")
        case "askuserquestion", "askquestion", "askuser", "requestuserinput", "notifyuser":
            return .init(headline: "Stellt dir eine Frage", symbol: "questionmark.bubble")
        case "askpermission":
            return .init(headline: "Bittet dich um Erlaubnis", symbol: "hand.raised")
        case "listpermissions":
            return .init(headline: "Prüft die eigenen Berechtigungen", symbol: "hand.raised")
        case "skill":
            let skill = text("skill", "name").map { AgentText.truncate($0, maxLength: 40) }
            return .init(headline: skill.map { "Lädt die Anleitung „\($0)“" } ?? "Lädt eine Anleitung", symbol: "book")
        case "toolsearch":
            return .init(headline: "Sucht ein passendes Werkzeug", symbol: "wrench.and.screwdriver")
        case "generateimage", "imagegen":
            return .init(headline: "Erstellt ein Bild", symbol: "photo")
        default:
            return .init(headline: "Nutzt das Werkzeug „\(readable(rawTool))“", note: note, symbol: "wrench.and.screwdriver")
        }
    }

    /// Mehrere Dateien aus einem Patch: „Bearbeitet A.swift und 2 weitere“.
    static func patch(files: [String]) -> AgentActivityPhrase {
        guard let first = files.first else { return describe(tool: "apply_patch") }
        let name = AgentText.truncate(URL(fileURLWithPath: first).lastPathComponent, maxLength: 48)
        let more = files.count - 1
        return .init(headline: "Bearbeitet \(name)" + (more > 0 ? " und \(more) weitere" : ""), symbol: "pencil")
    }

    // MARK: - Terminal-Befehle

    private static func command(in values: [String: Any]) -> AgentActivityPhrase {
        for key in ["command", "cmd", "commandline"] {
            if let text = values[key] as? String { return command(text) }
            if let parts = values[key] as? [String] { return command(parts.joined(separator: " ")) }
        }
        return .init(headline: "Führt einen Befehl aus", symbol: "terminal")
    }

    /// Ordnet einen Terminal-Befehl einer verständlichen Tätigkeit zu.
    static func command(_ raw: String) -> AgentActivityPhrase {
        var words = AgentShell.mainCommand(raw)
        // Starter wie `npx vitest` oder `uv run pytest`: das eigentliche Programm zählt.
        while let first = words.first {
            if ["npx", "bunx", "uvx"].contains(first), words.count > 1 {
                words.removeFirst()
            } else if ["uv", "poetry"].contains(first), words.count > 2, words[1] == "run" {
                words.removeFirst(2)
            } else if first.hasPrefix("python"), words.count > 2, words[1] == "-m" {
                words.removeFirst(2)
            } else {
                break
            }
        }
        guard let first = words.first else { return .init(headline: "Führt einen Befehl aus", symbol: "terminal") }
        let program = (first.split(separator: "/").last.map(String.init) ?? first).lowercased()
        let arguments = words.dropFirst().filter { !$0.hasPrefix("-") }
        let writesFile = words.contains { $0.hasPrefix(">") }
        func has(_ names: String...) -> Bool {
            arguments.contains { argument in names.contains { argument == $0 || argument.hasPrefix($0 + ":") } }
        }

        let tests = AgentActivityPhrase(headline: "Führt Tests aus", symbol: "checkmark.seal")
        let build = AgentActivityPhrase(headline: "Baut das Projekt", symbol: "hammer")
        let packages = AgentActivityPhrase(headline: "Installiert Pakete", symbol: "shippingbox")
        let style = AgentActivityPhrase(headline: "Prüft den Code-Stil", symbol: "checkmark.seal")

        switch program {
        case "git": return git(words)
        case "gh":
            switch words.dropFirst().first {
            case "pr": return .init(headline: "Arbeitet an einem Pull Request", symbol: "arrow.triangle.pull")
            case "run", "workflow": return .init(headline: "Prüft die Testläufe auf GitHub", symbol: "checkmark.seal")
            case "issue": return .init(headline: "Arbeitet an einem GitHub-Issue", symbol: "exclamationmark.circle")
            default: return .init(headline: "Fragt GitHub ab", symbol: "arrow.triangle.branch")
            }
        case "sb-delegate", "agy", "codex", "copilot", "claude":
            return .init(headline: "Beauftragt einen anderen Agenten", symbol: "person.2")
        case "pytest", "vitest", "jest", "xctest", "playwright", "tox":
            return tests
        case "xcodebuild", "swift", "cargo", "go", "npm", "pnpm", "yarn", "bun", "deno", "make", "gradle", "gradlew",
             "mvn", "dotnet":
            if has("test", "tests", "test-without-building") { return tests }
            if has("lint", "format", "fmt", "clippy") { return style }
            if has("install", "add", "ci", "i") { return packages }
            if has("dev", "start", "serve", "run") && !has("build") {
                return .init(headline: "Startet das Projekt", symbol: "play")
            }
            return build
        case "pip", "pip3", "brew", "apt", "apt-get", "gem", "pod": return packages
        case "eslint", "swiftlint", "swiftformat", "shellcheck", "ruff", "prettier", "black", "flake8": return style
        case "tsc", "mypy", "pyright", "swiftc": return .init(headline: "Prüft den Code auf Fehler", symbol: "checkmark.seal")
        case "cat" where writesFile, "echo" where writesFile, "printf" where writesFile, "tee":
            return .init(headline: "Schreibt eine Datei", symbol: "square.and.pencil")
        case "sed" where words.contains(where: { $0.hasPrefix("-i") }):
            return .init(headline: "Bearbeitet Dateien", symbol: "pencil")
        case "cat", "head", "tail", "sed", "less", "wc", "nl", "jq", "awk", "diff":
            return .init(headline: "Liest Dateien", symbol: "doc.text")
        case "ls", "tree", "pwd", "du", "stat", "file":
            return .init(headline: "Sieht sich Ordner an", symbol: "folder")
        case "find", "fd", "mdfind": return .init(headline: "Sucht passende Dateien", symbol: "magnifyingglass")
        case "grep", "rg", "ag": return .init(headline: "Durchsucht Dateien", symbol: "magnifyingglass")
        case "mkdir", "cp", "mv", "touch", "ln", "rsync", "chmod", "unzip", "tar", "zip":
            return .init(headline: "Ordnet Dateien", symbol: "folder")
        case "rm", "trash": return .init(headline: "Löscht Dateien", symbol: "trash")
        case "curl", "wget": return .init(headline: "Ruft Daten aus dem Netz ab", symbol: "globe")
        case "python", "python3", "node", "ruby", "perl", "osascript", "bash", "sh", "zsh":
            return .init(headline: "Führt ein Skript aus", symbol: "terminal")
        case "sqlite3", "psql", "mysql": return .init(headline: "Fragt eine Datenbank ab", symbol: "cylinder")
        case "docker", "docker-compose": return .init(headline: "Arbeitet mit Docker", symbol: "shippingbox")
        case "open": return .init(headline: "Öffnet eine App oder Datei", symbol: "arrow.up.forward.app")
        case "ps", "pgrep", "lsof", "top": return .init(headline: "Prüft laufende Programme", symbol: "gauge")
        case "kill", "pkill", "killall": return .init(headline: "Beendet ein Programm", symbol: "stop.circle")
        case "sleep", "wait": return .init(headline: "Wartet kurz", symbol: "hourglass")
        case "cd": return .init(headline: "Wechselt den Ordner", symbol: "folder")
        default:
            return .init(headline: "Führt einen Befehl aus", symbol: "terminal")
        }
    }

    private static func git(_ words: [String]) -> AgentActivityPhrase {
        // `git -C <ordner> status`: Option samt Wert überspringen.
        var rest = Array(words.dropFirst())
        while let option = rest.first, option.hasPrefix("-") {
            rest.removeFirst(option == "-C" || option == "-c" ? min(2, rest.count) : 1)
        }
        let headline = switch rest.first {
        case "status": "Prüft den Stand der Änderungen"
        case "diff", "show": "Sieht sich Änderungen an"
        case "log", "blame", "reflog": "Sieht sich den Git-Verlauf an"
        case "add": "Merkt Änderungen für den Commit vor"
        case "commit": "Speichert Änderungen als Commit"
        case "push": "Lädt Commits hoch"
        case "pull", "fetch", "clone": "Holt den neuesten Stand"
        case "checkout", "switch", "branch": "Wechselt oder verwaltet Branches"
        case "merge", "rebase", "cherry-pick": "Führt Änderungen zusammen"
        case "worktree": "Verwaltet Arbeitskopien"
        case "stash", "restore", "reset": "Setzt Änderungen zurück oder legt sie beiseite"
        default: "Arbeitet mit Git"
        }
        return .init(headline: headline, symbol: "arrow.triangle.branch")
    }

    // MARK: - Hilfsfunktionen

    /// „mcp__plugin_playwright__browser_click“ → „Nutzt playwright: browser click“.
    private static func mcp(_ raw: String) -> AgentActivityPhrase {
        let parts = raw.components(separatedBy: "__")
        let tool = readable(parts.last ?? raw)
        var server = parts.count > 2 ? parts[1] : ""
        for prefix in ["claude_ai_", "plugin_"] where server.hasPrefix(prefix) {
            server.removeFirst(prefix.count)
        }
        // Manche Server heißen nur wie ihre UUID; das hilft niemandem.
        let known = !server.isEmpty && UUID(uuidString: server) == nil
        return .init(
            headline: known ? "Nutzt \(readable(server)): \(tool)" : "Nutzt das Werkzeug „\(tool)“",
            symbol: "puzzlepiece.extension"
        )
    }

    private static func readable(_ raw: String) -> String {
        AgentText.truncate(raw.replacingOccurrences(of: "_", with: " "), maxLength: 40)
    }

    private static func normalize(_ raw: String) -> String {
        raw.lowercased().filter { $0 != "_" && $0 != "-" }
    }
}

/// Findet in einer Befehlszeile den Teil, der die eigentliche Arbeit macht.
nonisolated enum AgentShell {
    private static let setup: Set<String> = ["cd", "export", "set", "source", ".", "echo", "printf", "sleep", "true", "mkdir", "pwd"]
    private static let wrappers: Set<String> = ["sudo", "env", "time", "nohup", "command", "exec"]

    /// „cd app && FOO=1 swift test | tail“ → ["swift", "test"]. Anführungszeichen bleiben an den Wörtern erhalten.
    static func mainCommand(_ raw: String, depth: Int = 0) -> [String] {
        var parts = segments(raw)
        // `bash -lc '…'` bzw. ["bash", "-lc", "…"]: Inhalt statt der Hülle betrachten.
        if depth < 3, let first = parts.first, first.count > 2,
           ["bash", "sh", "zsh"].contains(first[0].split(separator: "/").last.map(String.init) ?? ""),
           first[1].hasPrefix("-"), first[1].hasSuffix("c") {
            let inner = Array(first.dropFirst(2))
            if let quote = inner[0].first, quote == "'" || quote == "\"", inner[0].count > 1, inner[0].last == quote {
                return mainCommand(String(inner[0].dropFirst().dropLast()), depth: depth + 1)
            }
            parts[0] = inner
        }

        var fallback: [String]?
        for part in parts {
            let words = Array(part.drop { wrappers.contains($0) || isAssignment($0) })
            guard let program = words.first else { continue }
            let writesFile = words.contains { $0.hasPrefix(">") } && (program == "echo" || program == "printf")
            if !setup.contains(program) || writesFile { return words }
            fallback = fallback ?? words
        }
        return fallback ?? []
    }

    private static func isAssignment(_ word: String) -> Bool {
        guard let equals = word.firstIndex(of: "="), equals != word.startIndex else { return false }
        return word[..<equals].allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }

    /// Zerlegt an `;`, `&&`, `||`, `|` und Zeilenumbrüchen, aber nie innerhalb von Anführungszeichen:
    /// Sonst könnte ein Stück Text (oder ein Geheimnis) wie ein Programmname aussehen.
    private static func segments(_ raw: String) -> [[String]] {
        var result: [[String]] = []
        var words: [String] = []
        var word = ""
        var quote: Character?
        var escaped = false
        var inComment = false

        func endWord() {
            if !word.isEmpty { words.append(word) }
            word = ""
        }
        func endSegment() {
            endWord()
            if !words.isEmpty { result.append(words) }
            words = []
        }

        for character in raw.prefix(4000) {
            if inComment {
                guard character.isNewline else { continue }
                inComment = false
            }
            if escaped {
                escaped = false
                if !character.isNewline { word.append(character) }
            } else if character == "\\", quote != "'" {
                escaped = true
            } else if let open = quote {
                word.append(character)
                if character == open { quote = nil }
            } else if character == "'" || character == "\"" {
                quote = character
                word.append(character)
            } else if character == "#", word.isEmpty {
                inComment = true
            } else if character == "&", word.hasSuffix(">") {
                word.append(character)  // Umleitung wie 2>&1
            } else if character.isNewline || character == ";" || character == "|" || character == "&" {
                endSegment()
            } else if character.isWhitespace {
                endWord()
            } else {
                word.append(character)
            }
        }
        endSegment()
        return result
    }
}
