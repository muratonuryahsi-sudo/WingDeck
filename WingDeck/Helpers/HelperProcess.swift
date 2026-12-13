//
//  HelperProcess.swift
//  WingDeck
//
//  Python-Helfer (Steckdosen, Roborock) als Kindprozess starten, überwachen und einzelne Befehle ausführen.
//

import Foundation

/// Ein Hintergrund-Helfer, den WingDeck als Kindprozess hält. Als Kind gilt die Local-Network-Freigabe
/// der App, und der Helfer beendet sich selbst, sobald WingDeck weg ist.
final class HelperProcess {
    let python: URL
    let script: URL
    let logFile: URL
    /// Weitere Dateien, ohne die der Helfer nicht laufen kann (Schlüssel, Anmeldung).
    let requiredFiles: [URL]

    private var process: Process?
    private var lastStart = Date.distantPast

    init(python: URL, script: URL, logFile: URL, requiredFiles: [URL] = []) {
        self.python = python
        self.script = script
        self.logFile = logFile
        self.requiredFiles = requiredFiles
    }

    var isConfigured: Bool {
        ([python, script] + requiredFiles).allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
    }

    var isRunning: Bool { process?.isRunning == true }

    enum StartResult: Equatable {
        case running, started, waiting, notConfigured
        case failed(String)
    }

    /// Startet den Daemon, falls er nicht läuft (höchstens alle 30 s ein neuer Versuch).
    @discardableResult
    func ensureRunning(arguments: [String] = ["daemon"]) -> StartResult {
        if isRunning { return .running }
        guard Date().timeIntervalSince(lastStart) > 30 else { return .waiting }
        lastStart = Date()
        guard isConfigured else { return .notConfigured }
        let process = Process()
        process.executableURL = python
        process.arguments = [script.path] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = Self.appendingHandle(logFile) ?? FileHandle.nullDevice
        do {
            try process.run()
            self.process = process
            return .started
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    func stop() {
        process?.terminate()
        process = nil
    }

    /// Führt einen einzelnen Befehl des Helfers aus und liefert stdout.
    func run(_ arguments: [String], timeout: TimeInterval = 20) async throws -> String {
        try await Self.run(python, arguments: [script.path] + arguments, timeout: timeout)
    }

    private static func appendingHandle(_ url: URL) -> FileHandle? {
        let path = url.path
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: nil)
        }
        let handle = FileHandle(forWritingAtPath: path)
        handle?.seekToEndOfFile()
        return handle
    }

    struct CommandError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Führt ein Kommando aus und liefert stdout; Fehlertext aus stderr, Abbruch nach `timeout`.
    nonisolated static func run(_ executable: URL, arguments: [String], timeout: TimeInterval = 20) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            let output = Pipe(), errors = Pipe()
            process.executableURL = executable
            process.arguments = arguments
            process.standardOutput = output
            process.standardError = errors
            process.terminationHandler = { process in
                let out = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                let err = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                if process.terminationStatus == 0 {
                    continuation.resume(returning: out)
                } else {
                    let message = err.split(separator: "\n").last.map(String.init) ?? "Fehler \(process.terminationStatus)"
                    continuation.resume(throwing: CommandError(message: message))
                }
            }
            do {
                try process.run()
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                    if process.isRunning { process.terminate() }
                }
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}
