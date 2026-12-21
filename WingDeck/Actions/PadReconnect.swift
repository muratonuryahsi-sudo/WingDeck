import AppKit
import ApplicationServices
import Observation
import os

@Observable
final class PadReconnect {
    enum Status: String {
        case idle = ""
        case working = "iPad wird verbunden …"
        case permission = "Bedienungshilfen für WingDeck erlauben."
        case retry = "iPad entsperren und USB-Audio prüfen."
        case multiple = "Bitte nur ein iPad anschließen."
        case muted = "Verbindung bei Stummschaltung pausiert."
    }

    var enabled = UserDefaults.standard.object(forKey: "autoConnectPad") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "autoConnectPad")
            schedule()
        }
    }
    private(set) var status = Status.idle
    @ObservationIgnored private let usb = PadUSB()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var audioAvailable = false
    @ObservationIgnored private var sleeping = false
    @ObservationIgnored private weak var monitor: MicrophoneMonitor?
    private let log = Logger(subsystem: "de.muratonuryahsi.WingDeck", category: "USB")

    func start(_ monitor: MicrophoneMonitor) {
        self.monitor = monitor
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidWakeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.sleeping = name == NSWorkspace.willSleepNotification
                    self?.schedule()
                }
            })
        }
        usb.start { [weak self] in self?.schedule() }
    }

    func stop() {
        cancel()
        usb.stop()
        for token in observers { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        observers.removeAll()
    }

    func cancel() {
        task?.cancel()
        task = nil
        status = .idle
    }

    /// Auch nach Ablauf des kurzen Verbindungsversuchs kann das entsperrte iPad
    /// erstmals in CoreAudio erscheinen. Keine Wiederholung bei reiner Ausgabewahl.
    func audioChanged(available: Bool) {
        let appeared = available && !audioAvailable
        audioAvailable = available
        if appeared { schedule() }
    }

    func schedule() {
        cancel()
        guard enabled, !sleeping, monitor?.switching == false else { return }
        task = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            await self?.connect()
        }
    }

    enum Step: Equatable { case skip, blocked, select, enable, ambiguous }

    static func step(count: Int, selectedPad: Bool, internalInput: Bool, muted: Bool,
                     audioPads: Int) -> Step {
        guard count > 0, !selectedPad else { return .skip }
        guard count == 1, audioPads < 2 else { return .ambiguous }
        guard internalInput else { return .skip }
        guard !muted else { return .blocked }
        return audioPads == 1 ? .select : .enable
    }

    private func connect() async {
        var setup: NSRunningApplication?
        var pressed = false
        var selected = false
        for attempt in 0..<18 {
            if attempt > 0 {
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            }
            guard !Task.isCancelled, enabled, !sleeping, monitor?.switching == false else { return }
            guard let inputs = AudioDevices.snapshot()[.input], let current = inputs.selected else { continue }
            let pads = inputs.devices.filter(\.isUSBPad)
            let decision = Self.step(count: PadUSB.count(), selectedPad: current.isUSBPad,
                                      internalInput: AudioDevices.isBuiltIn(current.id),
                                      muted: AudioDevices.muted(.input, device: current.id) != false,
                                      audioPads: pads.count)
            if attempt == 0 { log.info("USB-Prüfung: \(String(describing: decision), privacy: .public)") }
            switch decision {
            case .skip: status = .idle; return
            case .ambiguous: status = .multiple; return
            case .blocked: status = .muted; return
            case .select:
                guard !selected, let pad = pads.first else { continue }
                guard AudioDevices.current(.input) == current.id,
                      AudioDevices.muted(.input, device: current.id) == false else { return }
                selected = AudioDevices.select(pad.id, for: .input)
            case .enable:
                guard !pressed else { continue }
                guard AXIsProcessTrusted() else {
                    log.notice("USB-Audio benötigt Bedienungshilfen")
                    status = .permission
                    return
                }
                status = .working
                if let setup {
                    pressed = PadAudioSetup.activate(in: setup)
                } else {
                    setup = await PadAudioSetup.application()
                }
            }
        }
        if !Task.isCancelled { status = .retry }
    }
}
