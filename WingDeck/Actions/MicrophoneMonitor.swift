import AVFoundation
import CoreAudio
import Foundation
import Observation

/// Stille ist kein Verbindungsabbruch. Nur ein verschwundenes iPad löst den Wechsel aus.
struct InputBackup {
    private(set) var watched: AudioDeviceID?
    private(set) var lost: AudioDeviceID?
    private var blocked = false

    mutating func updateMute(_ muted: Bool?, device: AudioDeviceID) {
        guard watched == device else { return }
        blocked = muted != false
    }

    mutating func update(_ inputs: AudioSelection, ipad: Bool, muted: Bool,
                         enabled: Bool, builtIn: AudioDeviceID?) -> AudioDeviceID? {
        if ipad, let selected = inputs.selected {
            lost = nil
            watched = selected.id
            blocked = muted
            return nil
        }
        if let lost, inputs.devices.contains(where: { $0.id == lost }) { self.lost = nil }
        guard let watched else { return nil }
        self.watched = nil
        // Bewusste Gerätewahl, während das iPad weiter verfügbar ist.
        guard !inputs.devices.contains(where: { $0.id == watched }) else { return nil }
        lost = watched
        guard enabled, !blocked, !muted, let builtIn, inputs.current != builtIn else { return nil }
        return builtIn
    }

    mutating func acknowledge() { lost = nil }
}

nonisolated enum InputSignal: String {
    case ready = "Verbunden"
    case standby = "Bereit"
    case waiting = "Prüfe …"
    case live = "Signal"
    case quiet = "Kein Signal"
    case lost = "iPad getrennt"
    case missing = "Getrennt"
    case denied = "Zugriff fehlt"
    case failed = "Messfehler"
}

nonisolated struct SignalWindow {
    var started: TimeInterval = -.infinity
    private var lastSignal = -Double.infinity
    private var lastSample = -Double.infinity

    mutating func receive(_ decibels: Float, at now: TimeInterval) {
        lastSample = now
        if decibels.isFinite && decibels > -55 { lastSignal = now }
    }

    func status(at now: TimeInterval) -> InputSignal {
        if !lastSample.isFinite && now - started < 2 { return .waiting }
        guard now - lastSample <= 2 else { return .failed }
        return now - lastSignal < 2 ? .live : .quiet
    }
}

/// Die Sitzung ist fest an die USB-UID gebunden. Nur Pegelwerte verlassen die Audio-Queue.
private nonisolated final class InputMeter: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "WingDeck.Mikrofon")
    private var session: AVCaptureSession?
    private var window = SignalWindow()

    func start(uid: String) async -> Bool {
        await withCheckedContinuation { result in
            queue.async { [self] in
                guard let device = AVCaptureDevice(uniqueID: uid),
                      let input = try? AVCaptureDeviceInput(device: device) else {
                    result.resume(returning: false)
                    return
                }
                let session = AVCaptureSession()
                let output = AVCaptureAudioDataOutput()
                guard session.canAddInput(input) else { result.resume(returning: false); return }
                session.addInput(input)
                guard session.canAddOutput(output) else { result.resume(returning: false); return }
                session.addOutput(output)
                output.setSampleBufferDelegate(self, queue: queue)
                guard InputActivity.isExternal(uid: uid) else { result.resume(returning: false); return }
                self.session = session
                self.window.started = ProcessInfo.processInfo.systemUptime
                session.startRunning()
                result.resume(returning: session.isRunning)
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let level = connection.audioChannels.map(\.averagePowerLevel).max() ?? -.infinity
        window.receive(level, at: ProcessInfo.processInfo.systemUptime)
    }

    func status() async -> InputSignal {
        await withCheckedContinuation { result in
            queue.async { [self] in
                let now = ProcessInfo.processInfo.systemUptime
                result.resume(returning: window.status(at: now))
            }
        }
    }

    func stop() {
        queue.async { [self] in
            session?.stopRunning()
            session = nil
        }
    }
}

@Observable
final class MicrophoneMonitor {
    let reconnect = PadReconnect()
    private(set) var backup = InputBackup()
    var enabled = UserDefaults.standard.object(forKey: "ipadBackup") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "ipadBackup") }
    }
    var measure = UserDefaults.standard.bool(forKey: "ipadMeter") {
        didSet { UserDefaults.standard.set(measure, forKey: "ipadMeter") }
    }
    private(set) var signal = InputSignal.ready
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var muteWatcher: Task<Void, Never>?
    @ObservationIgnored private var muteDevice: AudioDeviceID?
    @ObservationIgnored var switching = false

    func start() {
        reconnect.start(self)
        watcher?.cancel()
        watcher = Task { [weak self] in
            for await _ in AudioDevices.changes() {
                guard !Task.isCancelled else { break }
                self?.refresh()
            }
        }
    }

    func stop() {
        reconnect.stop()
        watcher?.cancel()
        watcher = nil
        observeMute(nil)
    }

    private func observeMute(_ device: AudioDeviceID?) {
        guard muteDevice != device else { return }
        muteWatcher?.cancel()
        muteDevice = device
        guard let device else { return }
        muteWatcher = Task { [weak self] in
            for await _ in AudioDevices.inputMuteChanges(device) {
                guard !Task.isCancelled else { return }
                self?.backup.updateMute(AudioDevices.muted(.input, device: device), device: device)
            }
            if !Task.isCancelled { self?.backup.updateMute(nil, device: device) }
        }
    }
    func acknowledge() { backup.acknowledge() }

    private func mutedTemporaryInput(_ inputs: AudioSelection) -> Bool {
        guard let id = inputs.current else { return false }
        return AudioDevices.isBuiltIn(id) && AudioDevices.muted(.input, device: id) != false
    }

    func refresh() {
        guard !switching, let inputs = AudioDevices.snapshot()[.input] else { return }
        let internalID = inputs.devices.first { AudioDevices.isBuiltIn($0.id) }?.id
        let ipad = inputs.selected?.isUSBPad == true
        if let prior = backup.watched, !ipad, inputs.selected != nil,
           inputs.devices.contains(where: { $0.id == prior }), !mutedTemporaryInput(inputs) {
            reconnect.enabled = false
        }
        reconnect.audioChanged(available: inputs.devices.contains(where: \.isUSBPad))
        if ipad { reconnect.cancel() }
        // Nur beim manuellen Stummschalten wählt MicrophoneSwitch einen stummen Eingang.
        // Bei Kabelverlust soll das bereits offene interne Mikrofon übernehmen.
        // Bei vorhandener Eigenschaft ist ein Lesefehler dagegen ein Sperrgrund.
        let hasMute = inputs.selected.map { AudioDevices.hasInputMute($0.id) } ?? false
        let muted = hasMute && AudioDevices.muted(.input, device: inputs.current) != false
        observeMute(ipad && hasMute ? inputs.current : nil)
        let target = backup.update(inputs, ipad: ipad,
                                   muted: muted, enabled: enabled, builtIn: internalID)
        guard let target, AudioDevices.current(.input) == inputs.current,
              AudioDevices.muted(.input, device: target) == false else { return }
        // Niemals ein Mikrofon freischalten. Die Anzeige folgt dem echten Standardgerät.
        _ = AudioDevices.select(target, for: .input)
    }

    func monitor(uid: String?) async {
        signal = .ready
        guard let uid else { return }
        let events = InputEvents()
        var meter: InputMeter?
        var attempted = false
        events.start()
        defer {
            meter?.stop()
            events.stop()
        }
        for await _ in events.events {
            guard !Task.isCancelled else { return }
            events.update()
            guard !events.asleep, InputActivity.isExternal(uid: uid) else {
                meter?.stop()
                meter = nil
                events.setMeasuring(false)
                attempted = false
                switch AVCaptureDevice.authorizationStatus(for: .audio) {
                case .denied, .restricted: signal = .denied
                default: signal = .standby
                }
                continue
            }
            if let meter {
                let status = await meter.status()
                guard !Task.isCancelled else { return }
                signal = status
                continue
            }
            // Keine Wiederholungsschleife bei verweigertem Zugriff oder Startfehler.
            guard !attempted else { continue }
            attempted = true
            signal = .waiting
            let allowed = await AVCaptureDevice.requestAccess(for: .audio)
            guard !Task.isCancelled else { return }
            guard allowed else { signal = .denied; continue }
            guard !events.asleep, InputActivity.isExternal(uid: uid) else {
                attempted = false
                signal = .standby
                continue
            }
            let candidate = InputMeter()
            meter = candidate
            let started = await candidate.start(uid: uid)
            guard !Task.isCancelled else { return }
            guard started, !events.asleep, InputActivity.isExternal(uid: uid) else {
                candidate.stop()
                meter = nil
                attempted = !started && !events.asleep && InputActivity.isExternal(uid: uid)
                signal = attempted ? .failed : .standby
                continue
            }
            events.setMeasuring(true)
        }
    }
}
