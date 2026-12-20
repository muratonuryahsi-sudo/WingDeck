import CoreAudio
import Testing
@testable import WingDeck

struct AudioDeviceTests {
    @Test func trenntEingangUndAusgabe() {
        #expect(AudioRoute.input.selector == kAudioHardwarePropertyDefaultInputDevice)
        #expect(AudioRoute.output.selector == kAudioHardwarePropertyDefaultOutputDevice)
        #expect(AudioRoute.input.scope == kAudioDevicePropertyScopeInput)
        #expect(AudioRoute.output.scope == kAudioDevicePropertyScopeOutput)
    }

    @Test func erkenntGleichnamigeGeräteUndGetrenntesMikrofon() {
        let first = AudioDevice(id: 1, name: "iPhone")
        let second = AudioDevice(id: 2, name: "iPhone")
        var selection = AudioSelection(devices: [first, second], current: 2)
        #expect(selection.selected == second)
        selection.devices = [first]
        #expect(selection.selected == nil)
    }
}
