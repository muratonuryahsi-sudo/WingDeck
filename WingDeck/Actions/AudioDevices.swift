import CoreAudio
import Foundation

nonisolated enum AudioRoute: CaseIterable, Sendable {
    case input, output

    var selector: AudioObjectPropertySelector {
        switch self {
        case .input: kAudioHardwarePropertyDefaultInputDevice
        case .output: kAudioHardwarePropertyDefaultOutputDevice
        }
    }

    var scope: AudioObjectPropertyScope {
        self == .input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
    }
}

nonisolated struct AudioDevice: Identifiable, Equatable, Sendable {
    let id: AudioDeviceID
    let name: String
    var isUSBPad: Bool { name.localizedCaseInsensitiveContains("iPad") && AudioDevices.isUSB(id) }
}

nonisolated struct AudioSelection: Equatable, Sendable {
    var devices: [AudioDevice] = []
    var current: AudioDeviceID?

    var selected: AudioDevice? {
        devices.first { $0.id == current }
    }
}

/// Geräteauswahl ohne eigenen Audiostream.
nonisolated enum AudioDevices {
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        .init(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func value(
        _ selector: AudioObjectPropertySelector,
        device: AudioObjectID = system,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> UInt32? {
        var property = address(selector, scope: scope)
        var result: UInt32 = 0
        var size = UInt32(MemoryLayout.size(ofValue: result))
        guard AudioObjectGetPropertyData(device, &property, 0, nil, &size, &result) == noErr else { return nil }
        return result
    }

    private static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var property = address(selector)
        var result: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: result))
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &result) == noErr,
              let result else { return nil }
        return result.takeRetainedValue() as String
    }

    static func uid(_ id: AudioDeviceID) -> String? {
        string(id, kAudioDevicePropertyDeviceUID)
    }

    static func isUSB(_ id: AudioDeviceID) -> Bool {
        value(kAudioDevicePropertyTransportType, device: id) == kAudioDeviceTransportTypeUSB
    }

    static func isBuiltIn(_ id: AudioDeviceID) -> Bool {
        value(kAudioDevicePropertyTransportType, device: id) == kAudioDeviceTransportTypeBuiltIn
    }

    static func current(_ route: AudioRoute) -> AudioDeviceID? {
        value(route.selector)
    }

    static func muted(_ route: AudioRoute, device: AudioDeviceID? = nil) -> Bool? {
        guard let id = device ?? current(route),
              let flag = value(kAudioDevicePropertyMute, device: id, scope: route.scope) else { return nil }
        return flag != 0
    }

    static func hasInputMute(_ id: AudioDeviceID) -> Bool {
        var property = address(kAudioDevicePropertyMute, scope: AudioRoute.input.scope)
        return AudioObjectHasProperty(id, &property)
    }

    static func inputMuteChanges(_ id: AudioDeviceID) -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            var property = address(kAudioDevicePropertyMute, scope: AudioRoute.input.scope)
            let listener: AudioObjectPropertyListenerBlock = { _, _ in continuation.yield(()) }
            guard AudioObjectAddPropertyListenerBlock(id, &property, .main, listener) == noErr else {
                continuation.finish()
                return
            }
            continuation.onTermination = { _ in
                var property = address(kAudioDevicePropertyMute, scope: AudioRoute.input.scope)
                AudioObjectRemovePropertyListenerBlock(id, &property, .main, listener)
            }
            continuation.yield(())
        }
    }

    static func canMute(_ id: AudioDeviceID) -> Bool {
        var property = address(kAudioDevicePropertyMute, scope: AudioRoute.input.scope)
        var writable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(id, &property, &writable) == noErr && writable.boolValue
    }

    static func setInputMute(_ muted: Bool, device: AudioDeviceID) -> Bool {
        var property = address(kAudioDevicePropertyMute, scope: AudioRoute.input.scope)
        var flag: UInt32 = muted ? 1 : 0
        return AudioObjectSetPropertyData(device, &property, 0, nil, 4, &flag) == noErr
    }

    static func snapshot() -> [AudioRoute: AudioSelection] {
        var property = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size) == noErr, size > 0 else { return [:] }
        let stride = MemoryLayout<AudioDeviceID>.stride
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / stride)
        guard AudioObjectGetPropertyData(system, &property, 0, nil, &size, &ids) == noErr else { return [:] }

        return Dictionary(uniqueKeysWithValues: AudioRoute.allCases.map { route in
            let devices = ids.prefix(Int(size) / stride).compactMap { id -> AudioDevice? in
                guard value(kAudioDevicePropertyDeviceCanBeDefaultDevice, device: id, scope: route.scope) == 1,
                      let name = string(id, kAudioObjectPropertyName) else { return nil }
                return AudioDevice(id: id, name: name)
            }
            return (route, AudioSelection(devices: devices, current: value(route.selector)))
        })
    }

    static func select(_ id: AudioDeviceID, for route: AudioRoute) -> Bool {
        var property = address(route.selector)
        var device = id
        return AudioObjectSetPropertyData(system, &property, 0, nil,
                                          UInt32(MemoryLayout.size(ofValue: device)), &device) == noErr
    }

    static func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let selectors = [kAudioHardwarePropertyDevices] + AudioRoute.allCases.map(\.selector)
            let listener: AudioObjectPropertyListenerBlock = { _, _ in continuation.yield(()) }
            for selector in selectors {
                var property = address(selector)
                AudioObjectAddPropertyListenerBlock(system, &property, .main, listener)
            }
            continuation.onTermination = { _ in
                for selector in selectors {
                    var property = address(selector)
                    AudioObjectRemovePropertyListenerBlock(system, &property, .main, listener)
                }
            }
            continuation.yield(())
        }
    }
}
