import Testing
@testable import WingDeck

struct PadReconnectTests {
    @Test func usbOhneAudioBrauchtFreigabe() {
        #expect(PadReconnect.step(count: 1, selectedPad: false, internalInput: true, muted: false, audioPads: 0) == .enable)
        #expect(PadReconnect.step(count: 1, selectedPad: false, internalInput: true, muted: false, audioPads: 1) == .select)
    }

    @Test func keineUmschaltungBeiStummOderAndererQuelle() {
        for available in 0...1 {
            #expect(PadReconnect.step(count: 1, selectedPad: false, internalInput: true, muted: true, audioPads: available) == .blocked)
            #expect(PadReconnect.step(count: 1, selectedPad: false, internalInput: false, muted: false, audioPads: available) == .skip)
        }
    }

    @Test func eindeutigUndIdempotent() {
        #expect(PadReconnect.step(count: 0, selectedPad: false, internalInput: true, muted: false, audioPads: 0) == .skip)
        #expect(PadReconnect.step(count: 2, selectedPad: false, internalInput: true, muted: false, audioPads: 0) == .ambiguous)
        #expect(PadReconnect.step(count: 1, selectedPad: true, internalInput: false, muted: false, audioPads: 1) == .skip)
    }

    @Test func nurIPadZeileMitIOSKennzeichnung() {
        #expect(PadAudioSetup.matches(labels: ["", "iPad von Onur"], descriptions: ["iOS-Gerät", ""]))
        #expect(!PadAudioSetup.matches(labels: ["iPhone"], descriptions: ["iOS-Gerät"]))
        #expect(!PadAudioSetup.matches(labels: ["iPad"], descriptions: ["USB"]))
    }

    @Test func niemalsDeaktivieren() {
        for title in ["Aktivieren", "Enable", "Etkinleştir"] { #expect(PadAudioSetup.isEnable(title)) }
        for title in ["Deaktivieren", "Disable", "Nicht aktivieren", ""] { #expect(!PadAudioSetup.isEnable(title)) }
    }
}
