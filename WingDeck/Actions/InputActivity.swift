import AppKit
import CoreAudio
import Foundation

/// Nur CoreAudio-Metadaten. Die eigene Messung darf sich nie selbst am Leben halten.
nonisolated enum InputActivity {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func matches(pid: UInt32?, ownPID: UInt32, running: UInt32?,
                        inputs: [AudioObjectID]?, device: AudioDeviceID) -> Bool {
        guard let pid, pid > 0, pid <= Int32.max, pid != ownPID, running == 1, device != 0 else { return false }
        return inputs?.contains(device) == true
    }

    static func list(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                     scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID]? {
        var property = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: 0)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &property, 0, nil, &size) == noErr else { return nil }
        if size == 0 { return [] }
        let stride = UInt32(MemoryLayout<AudioObjectID>.stride)
        guard size.isMultiple(of: stride) else { return nil }
        var values = [AudioObjectID](repeating: 0, count: Int(size / stride))
        guard AudioObjectGetPropertyData(object, &property, 0, nil, &size, &values) == noErr else { return nil }
        return Array(values.prefix(Int(size / stride)))
    }

    static func isExternal(uid: String) -> Bool {
        guard let device = AudioDevices.current(.input), AudioDevices.uid(device) == uid,
              AudioDevices.value(kAudioDevicePropertyDeviceIsAlive, device: device) == 1,
              !AudioDevices.hasInputMute(device) || AudioDevices.muted(.input, device: device) == false,
              let processes = list(system, kAudioHardwarePropertyProcessObjectList) else { return false }
        let own = UInt32(getpid())
        return processes.contains { process in
            guard AudioDevices.value(kAudioProcessPropertyIsRunningInput, device: process) == 1,
                  let pid = AudioDevices.value(kAudioProcessPropertyPID, device: process), pid != own else { return false }
            return matches(pid: pid, ownPID: own, running: 1,
                           inputs: list(process, kAudioProcessPropertyDevices, scope: AudioRoute.input.scope),
                           device: device)
        }
    }
}

/// Im Leerlauf gibt es keinen Timer. Die Listener liefern nur einen Anlass zur erneuten Prüfung.
final class InputEvents {
    private let channel = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    var events: AsyncStream<Void> { channel.stream }
    private var pulse: Task<Void, Never>?
    private var processes = Set<AudioObjectID>()
    private var powerObservers: [NSObjectProtocol] = []
    private(set) var asleep = false
    private lazy var listener: AudioObjectPropertyListenerBlock = { [sink = channel.continuation] _, _ in
        sink.yield(())
    }

    private func listen(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, add: Bool) {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: 0)
        if add {
            AudioObjectAddPropertyListenerBlock(object, &address, .main, listener)
        } else {
            AudioObjectRemovePropertyListenerBlock(object, &address, .main, listener)
        }
    }

    private func observe(_ process: AudioObjectID, add: Bool) {
        listen(process, kAudioProcessPropertyIsRunningInput, add: add)
        listen(process, kAudioProcessPropertyDevices, scope: AudioRoute.input.scope, add: add)
    }

    func start() {
        listen(InputActivity.system, kAudioHardwarePropertyProcessObjectList, add: true)
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification] {
            powerObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.asleep = name == NSWorkspace.willSleepNotification
                    self?.channel.continuation.yield(())
                }
            })
        }
        channel.continuation.yield(())
    }

    func update() {
        guard let ids = InputActivity.list(InputActivity.system, kAudioHardwarePropertyProcessObjectList) else { return }
        let current = Set(ids)
        for id in processes.subtracting(current) { observe(id, add: false) }
        for id in current.subtracting(processes) { observe(id, add: true) }
        processes = current
    }

    /// Nur während der Messung. Jeder Pegelabruf prüft auch auf verlorene Stop-Ereignisse.
    func setMeasuring(_ active: Bool) {
        guard active != (pulse != nil) else { return }
        pulse?.cancel()
        pulse = nil
        guard active else { return }
        pulse = Task { [sink = channel.continuation] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                sink.yield(())
            }
        }
    }

    func stop() {
        setMeasuring(false)
        channel.continuation.finish()
        for token in powerObservers { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        for id in processes { observe(id, add: false) }
        listen(InputActivity.system, kAudioHardwarePropertyProcessObjectList, add: false)
    }
}
