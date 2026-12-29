import Foundation

nonisolated struct LocalSite: Identifiable, Sendable {
    struct Command: Sendable {
        let executable: String
        let arguments: [String]
        let environment: [String: String]
        let directory: String
    }

    let id: String
    let name: String
    let project: String
    let folder: String
    let port: Int?
    var command: Command?
    var address: URL?

    var url: URL? { address ?? port.flatMap { URL(string: "http://localhost:\($0)/") } }

    private struct Configuration: Decodable {
        let name, runtimeExecutable, cwd, url: String?
        let runtimeArgs: [String]?
        let env: [String: String]?
        let port: Int?
    }

    static func parse(_ data: Data, project: String, folder: String) -> [Self] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = json["configurations"] as? [Any] else { return [] }
        return entries.enumerated().compactMap { index, entry in
            guard let object = entry as? [String: Any],
                  let bytes = try? JSONSerialization.data(withJSONObject: object),
                  let config = try? JSONDecoder().decode(Configuration.self, from: bytes) else { return nil }
            let port = config.port.flatMap { (1...65535).contains($0) ? $0 : nil }
            let base = URL(fileURLWithPath: project, isDirectory: true)
            let directory = URL(fileURLWithPath: config.cwd ?? ".", isDirectory: true, relativeTo: base)
                .standardizedFileURL.path
            var site = Self(id: "\(project)#\(index)", name: config.name ?? base.lastPathComponent,
                            project: project, folder: folder, port: port)
            if let executable = config.runtimeExecutable, !executable.trimmingCharacters(in: .whitespaces).isEmpty,
               port != nil, contains(directory, in: project) {
                site.command = Command(executable: executable, arguments: config.runtimeArgs ?? [],
                                       environment: config.env ?? [:], directory: directory)
            }
            if let raw = config.url, let url = URL(string: raw, relativeTo: site.url)?.absoluteURL,
               ["http", "https"].contains(url.scheme?.lowercased()),
               ["localhost", "127.0.0.1", "::1", "[::1]"].contains(url.host?.lowercased()) {
                site.address = url
            }
            return site
        }
    }

    static func contains(_ path: String, in root: String) -> Bool {
        path == root || path.hasPrefix(root == "/" ? "/" : root + "/")
    }

    enum State: Equatable, Sendable {
        case stopped, starting, running(SiteListener), occupied(String), error(String)
    }

    func state(_ listeners: [SiteListener], pending: State? = nil) -> State {
        guard let port else { return .error("Port fehlt oder ist ungültig") }
        let matches = listeners.filter { $0.port == port }
        if let first = matches.first {
            if let foreign = matches.first(where: { !$0.allowed || !Self.contains($0.directory, in: project) }) {
                return .occupied(foreign.name)
            }
            return .running(first)
        }
        return pending ?? (command == nil ? .error("Startbefehl oder Arbeitsordner ungültig") : .stopped)
    }
}

nonisolated struct SiteListener: Hashable, Sendable {
    let pid: Int32
    let name: String
    let port: Int
    let uid: UInt32
    let birth: UInt64
    let directory: String
    let allowed: Bool

    func maySignal(_ current: [Self], user: UInt32) -> Bool {
        allowed && uid == user && pid > 1 && birth > 0 && !directory.isEmpty && current.contains(self)
    }

    static func candidates(_ live: [Self], root: String, sites: [LocalSite]) -> [Self] {
        let byPort = Dictionary(grouping: live, by: \.port)
        return live.filter { item in
            item.allowed && LocalSite.contains(item.directory, in: root)
                && byPort[item.port]?.count == 1
                && !sites.contains { $0.port == item.port && LocalSite.contains(item.directory, in: $0.project) }
        }
    }

    static func eligible(path: String, name: String) -> Bool {
        // Framework-Python (Homebrew, Xcode) läuft immer aus einem eigenen Python.app, ist aber kein Programm mit Fenster.
        let isPython = path.hasSuffix("/Resources/Python.app/Contents/MacOS/Python")
        let lower = path.lowercased()
        let binary = (lower as NSString).lastPathComponent
        return !path.isEmpty && (isPython || !lower.contains(".app/")) && !lower.hasPrefix("/system/")
            && !lower.hasPrefix("/usr/libexec/") && !lower.hasPrefix("/usr/sbin/")
            && !["claude", "codex"].contains { binary.hasPrefix($0) || name.lowercased().hasPrefix($0) }
    }

    struct Socket: Hashable {
        let pid: Int32
        let name: String
        let uid: UInt32
        let port: Int
    }

    /// lsof -Fpcun liefert für IPv4 und IPv6 oft zwei Zeilen für denselben Port.
    static func sockets(_ output: String) -> Set<Socket> {
        var result = Set<Socket>()
        var pid: Int32?, uid: UInt32?, name = ""
        for line in output.split(separator: "\n") {
            let value = line.dropFirst()
            switch line.first {
            case "p": pid = Int32(value); uid = nil; name = ""
            case "c": name = String(value)
            case "u": uid = UInt32(value)
            case "n":
                guard let pid, pid > 1, let uid, let colon = value.lastIndex(of: ":"),
                      let port = Int(value[value.index(after: colon)...]), (1...65535).contains(port) else { continue }
                result.insert(Socket(pid: pid, name: name, uid: uid, port: port))
            default: break
            }
        }
        return result
    }
}
