import Testing
@testable import WingDeck

struct MicrophoneMonitorTests {
    private let pad = AudioDevice(id: 1, name: "iPad")
    private let mac = AudioDevice(id: 2, name: "Intern")
    private let phone = AudioDevice(id: 3, name: "iPhone")

    private func armed() -> InputBackup {
        var backup = InputBackup()
        _ = backup.update(.init(devices: [pad, mac], current: 1), ipad: true,
                          muted: false, enabled: true, builtIn: 2)
        return backup
    }

    @Test func pegelMitNachlaufUndAusbleibendenMesswerten() {
        var window = SignalWindow()
        window.started = 0
        #expect(window.status(at: 0.35) == .waiting)
        #expect(window.status(at: 2) == .failed)
        window.receive(-90, at: 0)
        #expect(window.status(at: 0) == .quiet)
        window.receive(-35, at: 1)
        window.receive(-100, at: 2)
        #expect(window.status(at: 2.9) == .live)
        #expect(window.status(at: 3) == .quiet)
        #expect(window.status(at: 5) == .failed)
    }

    @Test func ersatzNurEinmalNachTrennung() {
        var backup = armed()
        let devices = AudioSelection(devices: [mac, phone], current: 3)
        let first = backup.update(devices, ipad: false, muted: false, enabled: true, builtIn: 2)
        #expect(first == 2)
        #expect(backup.lost == 1)
        let second = backup.update(devices, ipad: false, muted: false, enabled: true, builtIn: 2)
        #expect(second == nil)
        backup.acknowledge()
        #expect(backup.lost == nil)
    }

    @Test func manuelleAuswahlEntwaffnetErsatz() {
        var backup = armed()
        _ = backup.update(.init(devices: [pad, mac, phone], current: 3), ipad: false,
                          muted: false, enabled: true, builtIn: 2)
        let target = backup.update(.init(devices: [mac, phone], current: 3), ipad: false,
                                   muted: false, enabled: true, builtIn: 2)
        #expect(target == nil)
        #expect(backup.lost == nil)
    }

    @Test func keinWechselBeiStummOderDeaktiviertemErsatz() {
        for muted in [true, false] {
            var backup = armed()
            let target = backup.update(.init(devices: [mac], current: nil), ipad: false,
                                       muted: muted, enabled: muted, builtIn: 2)
            #expect(target == nil)
            #expect(backup.lost == 1)
        }
    }

    @Test func externeStummschaltungUndLesefehlerSperrenErsatz() {
        for value: Bool? in [true, nil] {
            var backup = armed()
            backup.updateMute(value, device: 1)
            let target = backup.update(.init(devices: [mac], current: nil), ipad: false,
                                       muted: false, enabled: true, builtIn: 2)
            #expect(target == nil)
            #expect(backup.lost == 1)
        }
    }

    @Test func systemHatBereitsGewechselt() {
        var backup = armed()
        let target = backup.update(.init(devices: [mac], current: 2), ipad: false,
                                   muted: false, enabled: true, builtIn: 2)
        #expect(target == nil)
        #expect(backup.lost == 1)
        _ = backup.update(.init(devices: [pad, mac], current: 1), ipad: true,
                          muted: false, enabled: true, builtIn: 2)
        #expect(backup.lost == nil)
    }
}
