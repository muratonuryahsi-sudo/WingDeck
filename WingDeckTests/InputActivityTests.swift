import Testing
@testable import WingDeck

struct InputActivityTests {
    @Test func eigeneMessungUndFremdeGeräteZählenNicht() {
        #expect(!InputActivity.matches(pid: 8, ownPID: 8, running: 1, inputs: [100], device: 100))
        #expect(!InputActivity.matches(pid: 9, ownPID: 8, running: 1, inputs: [80], device: 100))
        #expect(!InputActivity.matches(pid: 9, ownPID: 8, running: 0, inputs: [100], device: 100))
    }

    @Test func unklareDatenSperrenMessung() {
        #expect(!InputActivity.matches(pid: nil, ownPID: 8, running: 1, inputs: [100], device: 100))
        #expect(!InputActivity.matches(pid: 0, ownPID: 8, running: 1, inputs: [100], device: 100))
        #expect(!InputActivity.matches(pid: 9, ownPID: 8, running: nil, inputs: [100], device: 100))
        #expect(!InputActivity.matches(pid: 9, ownPID: 8, running: 1, inputs: nil, device: 100))
        #expect(!InputActivity.matches(pid: 9, ownPID: 8, running: 1, inputs: [], device: 100))
    }

    @Test func letzterExternerNutzerBeendetMessung() {
        let sessions: [[UInt32]] = [[], [9], [9, 8, 10], [10, 8], [8], [], [9]]
        let active = sessions.map { clients in
            clients.contains { InputActivity.matches(pid: $0, ownPID: 8, running: 1, inputs: [80, 100], device: 100) }
        }
        #expect(active == [false, true, true, true, false, false, true])
    }
}
