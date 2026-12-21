import CoreAudio
import Foundation

/// Nur der macOS-Standardeingang wird umgeschaltet. Apps mit eigener Gerätewahl
/// können das ursprüngliche USB-Mikrofon weiterhin direkt verwenden.
struct MicrophoneSwitch {
    struct ReturnRoute: Codable, Equatable {
        let original: String
        let temporary: String
        let wasMuted: Bool
    }

    enum Step: Equatable {
        case setMute(Bool)
        case useSilentInput
        case restore(ReturnRoute)
    }

    static func next(uid: String, muted: Bool?, writable: Bool, saved: ReturnRoute?) -> Step {
        if let saved, saved.temporary == uid, muted == true { return .restore(saved) }
        if writable, let muted { return .setMute(!muted) }
        return .useSilentInput
    }

    private let defaults: UserDefaults
    private let key = "microphoneReturnRoute"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var saved: ReturnRoute? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(ReturnRoute.self, from: data)
    }

    private func verify(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<12 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(40))
        }
        return condition()
    }

    func toggle() async throws {
        let inputs = AudioDevices.snapshot()[.input]
        guard let id = inputs?.selected?.id, let uid = AudioDevices.uid(id) else {
            throw ActionError(message: "Kein Standardeingang verfügbar.")
        }
        let muted = AudioDevices.muted(.input, device: id)
        switch Self.next(uid: uid, muted: muted, writable: AudioDevices.canMute(id), saved: saved) {
        case .setMute(let target):
            guard AudioDevices.setInputMute(target, device: id),
                  await verify({ AudioDevices.current(.input) == id && AudioDevices.muted(.input) == target }) else {
                throw ActionError(message: "Mikrofonstatus nicht bestätigt. Bitte in der App prüfen.")
            }
            defaults.removeObject(forKey: key)
        case .useSilentInput:
            guard let other = inputs?.devices.first(where: {
                $0.id != id && AudioDevices.isBuiltIn($0.id) && AudioDevices.canMute($0.id)
            }), let otherUID = AudioDevices.uid(other.id),
               let prior = AudioDevices.muted(.input, device: other.id) else {
                throw ActionError(message: "Nicht stumm. Bitte direkt in der Mikrofon-App stummschalten.")
            }
            // Bei einem fehlgeschlagenen Rückweg den ursprünglichen Zustand behalten.
            let previous = saved
            let wasMuted = previous?.original == uid && previous?.temporary == otherUID
                ? (previous?.wasMuted ?? prior) && prior : prior
            let route = ReturnRoute(original: uid, temporary: otherUID, wasMuted: wasMuted)
            let data = try JSONEncoder().encode(route)
            guard prior || AudioDevices.setInputMute(true, device: other.id) else {
                throw ActionError(message: "Internes Mikrofon konnte nicht stummgeschaltet werden.")
            }
            guard await verify({ AudioDevices.muted(.input, device: other.id) == true }),
                  AudioDevices.current(.input) == id,
                  AudioDevices.select(other.id, for: .input) else {
                // Keine Freigabe, falls das interne Mikrofon inzwischen selbst aktiv ist.
                if !prior && AudioDevices.current(.input) == id {
                    _ = AudioDevices.setInputMute(false, device: other.id)
                }
                throw ActionError(message: "Eingangswechsel fehlgeschlagen. Bitte in der App stummschalten.")
            }
            defaults.set(data, forKey: key)
            guard await verify({ AudioDevices.current(.input) == other.id && AudioDevices.muted(.input) == true }) else {
                throw ActionError(message: "Wechsel nicht bestätigt. Bitte die Eingabe prüfen.")
            }
        case .restore(let route):
            guard let source = inputs?.devices.first(where: { AudioDevices.uid($0.id) == route.original }),
                  AudioDevices.select(source.id, for: .input),
                  await verify({ AudioDevices.current(.input) == source.id }) else {
                throw ActionError(message: "Vorheriges Mikrofon nicht verfügbar. Bitte Eingang wählen.")
            }
            if !route.wasMuted {
                guard AudioDevices.current(.input) == source.id,
                      AudioDevices.setInputMute(false, device: id),
                      await verify({ AudioDevices.muted(.input, device: id) == false }) else {
                    throw ActionError(message: "Eingang wiederhergestellt. Internes Mikrofon noch stumm.")
                }
            }
            defaults.removeObject(forKey: key)
        }
    }
}
