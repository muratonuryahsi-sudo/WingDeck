import Darwin
import Foundation

/// Alle Dateizugriffe und Prozessabfragen laufen außerhalb des Main Actors.
actor LocalSiteSystem {
    private var root = ""
    private var scanned = Date.distantPast
    private var configurations: [LocalSite] = []

    private func scan(_ base: URL, depth: Int = 0, folder: String = "") -> [LocalSite] {
        let file = base.appending(path: ".claude/launch.json")
        var sites: [LocalSite] = []
        if let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
           values.isRegularFile == true, (values.fileSize ?? 0) <= 1_048_576,
           file.resolvingSymlinksInPath().path == file.path, let data = try? Data(contentsOf: file) {
            sites = LocalSite.parse(data, project: base.path, folder: folder.isEmpty ? base.lastPathComponent : folder)
        }
        guard depth < 3 else { return sites }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        let children = (try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: Array(keys),
                                                                     options: .skipsHiddenFiles)) ?? []
        for child in children where !Task.isCancelled {
            let name = child.lastPathComponent
            guard !name.hasPrefix("."), !["node_modules", "build", "DerivedData"].contains(name),
                  let values = try? child.resourceValues(forKeys: keys),
                  values.isDirectory == true, values.isSymbolicLink != true else { continue }
            sites += scan(child, depth: depth + 1, folder: folder.isEmpty ? name : folder + "/" + name)
        }
        return sites
    }

    private func listener(_ socket: SiteListener.Socket) -> SiteListener {
        var info = proc_bsdinfo()
        var vnode = proc_vnodepathinfo()
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        let length = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard socket.uid == getuid(),
              proc_pidinfo(socket.pid, PROC_PIDVNODEPATHINFO, 0, &vnode, length) == length,
              proc_pidpath(socket.pid, &buffer, UInt32(buffer.count)) > 0,
              proc_pidinfo(socket.pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_uid == socket.uid, info.pbi_ruid == socket.uid else {
            return SiteListener(pid: socket.pid, name: socket.name, port: socket.port, uid: socket.uid,
                                birth: 0, directory: "", allowed: false)
        }
        let directory = withUnsafePointer(to: &vnode.pvi_cdir.vip_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        return SiteListener(pid: socket.pid, name: socket.name, port: socket.port, uid: socket.uid,
                            birth: info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec, directory: directory,
                            allowed: SiteListener.eligible(path: String(cString: buffer), name: socket.name))
    }

    private func listeners(pid: Int32? = nil) async throws -> [SiteListener] {
        let filter = pid.map { ["-a", "-p", String($0)] } ?? []
        let output: String
        do {
            output = try await HelperProcess.run(URL(filePath: "/usr/sbin/lsof"),
                                                 arguments: filter + ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpcun"], timeout: 4)
        } catch let error as HelperProcess.CommandError where error.message == "Fehler 1" {
            output = "" // lsof endet ohne Treffer mit 1 und ohne Meldung
        }
        return SiteListener.sockets(output).map(listener).sorted { $0.pid < $1.pid }
    }

    func snapshot(path: String, stopping: Set<SiteListener> = []) async throws -> ([LocalSite], [SiteListener]) {
        let base = URL(filePath: (path as NSString).expandingTildeInPath, directoryHint: .isDirectory)
            .standardizedFileURL.resolvingSymlinksInPath()
        guard path.hasPrefix("/") || path.hasPrefix("~/"), base.path != "/",
              (try? base.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else {
            throw HelperProcess.CommandError(message: "Suchordner nicht gefunden")
        }
        if root != base.path || Date.now.timeIntervalSince(scanned) >= 60 {
            let sites = scan(base)
            try Task.checkCancellation()
            root = base.path
            configurations = sites
            scanned = .now
        }
        var sites = configurations
        let live = try await listeners()
        try Task.checkCancellation()
        let candidates = SiteListener.candidates(live, root: base.path, sites: sites)
        await withTaskGroup(of: LocalSite?.self) { group in
            for item in candidates {
                group.addTask {
                    // Nach SIGTERM zählt bis zur Entscheidung über das Erzwingen derselbe Listener,
                    // auch wenn der bestätigte Server keine HTTP-Anfragen mehr annimmt.
                    if !stopping.contains(item) {
                        guard await HTMLProbe.check(item.port) else { return nil }
                    }
                    let name = URL(filePath: item.directory).lastPathComponent
                    let folder = String(item.directory.dropFirst(base.path.count + 1))
                    return LocalSite(id: "live-\(item.pid)-\(item.port)", name: name, project: item.directory,
                                     folder: folder.isEmpty ? name : folder, port: item.port)
                }
            }
            for await site in group {
                if let site { sites.append(site) }
            }
        }
        return (sites.sorted { ($0.folder, $0.name, $0.id) < ($1.folder, $1.name, $1.id) }, live)
    }

    func stop(_ expected: SiteListener, force: Bool) async throws {
        let current = try await listeners(pid: expected.pid)
        guard expected.maySignal(current, user: getuid()) else {
            throw HelperProcess.CommandError(message: "Prozess hat sich geändert. Bitte erneut prüfen.")
        }
        guard kill(expected.pid, force ? SIGKILL : SIGTERM) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EPERM)
        }
    }

    func start(_ site: LocalSite) async throws -> (process: Process, log: URL) {
        guard let command = site.command, let port = site.port,
              !((try await listeners()).contains { $0.port == port }) else {
            throw HelperProcess.CommandError(message: "Start nicht möglich. Port oder Konfiguration prüfen.")
        }
        let cwd = URL(filePath: command.directory, directoryHint: .isDirectory).resolvingSymlinksInPath()
        guard LocalSite.contains(cwd.path, in: site.project) else {
            throw HelperProcess.CommandError(message: "Arbeitsordner liegt außerhalb des Projekts")
        }
        var env = ProcessInfo.processInfo.environment.merging(command.environment) { _, value in value }
        let path = [env["PATH"] ?? "/usr/bin:/bin", "/opt/homebrew/bin", "/usr/local/bin",
                    NSHomeDirectory() + "/.local/bin"].joined(separator: ":")
        env["PATH"] = path
        let executable = command.executable
        let choices = executable.contains("/") ? [executable] : path.split(separator: ":").map { "\($0)/\(executable)" }
        guard let binary = choices.map({ URL(fileURLWithPath: $0, relativeTo: cwd).absoluteURL })
            .first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else {
            throw HelperProcess.CommandError(message: "Programm „\(executable)“ nicht gefunden")
        }
        let folder = URL.applicationSupportDirectory.appending(path: "WingDeck/LocalSites")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let log = folder.appending(path: "\(port)-\(UUID().uuidString).log")
        guard FileManager.default.createFile(atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600])
        else { throw CocoaError(.fileWriteUnknown) }
        let handle = try FileHandle(forWritingTo: log)
        defer { try? handle.close() }
        let process = Process()
        process.executableURL = binary
        process.currentDirectoryURL = cwd
        process.arguments = command.arguments
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = handle
        process.standardError = handle
        try process.run()
        return (process, log)
    }

    func lastLine(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let end = try handle.seekToEnd()
        try handle.seek(toOffset: end - min(end, 4096))
        let text = String(decoding: try handle.readToEnd() ?? Data(), as: UTF8.self)
        return text.split(whereSeparator: \.isNewline).last.map { String($0.suffix(300)) } ?? "Keine Logausgabe"
    }
}

/// Nur die Antwort des lokalen Ports prüfen, keine Weiterleitungen oder Anmeldedaten.
private nonisolated final class HTMLProbe: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    static func check(_ port: Int) async -> Bool {
        guard let url = URL(string: "http://localhost:\(port)/"), !Task.isCancelled else { return false }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 2
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config, delegate: HTMLProbe(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        guard let (_, response) = try? await session.bytes(from: url) else { return false }
        return response.mimeType == "text/html"
    }
}
