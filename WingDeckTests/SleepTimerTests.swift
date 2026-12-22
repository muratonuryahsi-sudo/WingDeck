import Foundation
import Testing
@testable import WingDeck

@MainActor
struct SleepTimerTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private final class Log { var steps: [String] = [] }

    /// Ersetzt alle Systemschritte, damit kein Test Bildschirme oder Mac schlafen legt.
    private func makeTimer(_ log: Log, sleeps: Bool = true, sleepError: String? = nil) -> SleepTimer {
        let timer = SleepTimer(actions: SleepActions(pauseMedia: {}, displaysOff: {}, sleepNow: {}))
        timer.actions = SleepActions(
            pauseMedia: { log.steps.append("pause") },
            displaysOff: { log.steps.append("displays"); throw ActionError(message: "egal") },
            sleepNow: { [weak timer] in
                log.steps.append("sleep")
                if let sleepError { throw ActionError(message: sleepError) }
                if sleeps { timer?.systemWillSleep() }
            },
            wait: { _ in await Task.yield() }
        )
        return timer
    }

    private func finish(_ timer: SleepTimer) async {
        for _ in 0..<2_000 where timer.isFallingAsleep { await Task.yield() }
    }

    @Test func abschnitteDesCountdowns() {
        let countdown = SleepCountdown(minutes: 30, now: now)
        #expect(countdown.stage(at: now) == .running)
        #expect(countdown.stage(at: now.addingTimeInterval(29 * 60)) == .warning)
        #expect(countdown.stage(at: now.addingTimeInterval(30 * 60)) == .due)
        #expect(countdown.stage(at: now.addingTimeInterval(30 * 60 + 91)) == .missed)
        #expect(countdown.fraction(at: now.addingTimeInterval(15 * 60)) == 0.5)
    }

    @Test func eigeneZeitInSchritten() {
        #expect(SleepTimer.customStep(from: 1, up: false) == 1)
        #expect(SleepTimer.customStep(from: 1, up: true) == 2)
        #expect(SleepTimer.customStep(from: 10, up: true) == 15)
        #expect(SleepTimer.customStep(from: 15, up: false) == 10)
        #expect(SleepTimer.customStep(from: 10, up: false) == 9)
        #expect(SleepTimer.customStep(from: 240, up: true) == 240)
    }

    @Test func kurzformDerRestzeit() {
        #expect(SleepCountdown.shortLabel(3600) == "60 Min")
        #expect(SleepCountdown.shortLabel(3541) == "60 Min")
        #expect(SleepCountdown.shortLabel(61) == "2 Min")
        #expect(SleepCountdown.shortLabel(60) == "60 s")
        #expect(SleepCountdown.shortLabel(-3) == "0 s")
    }

    @Test func pausiertDannBildschirmeDannRuhezustand() async {
        let log = Log()
        let timer = makeTimer(log)
        timer.start(minutes: 45, now: now)
        timer.check(at: now.addingTimeInterval(44 * 60))
        #expect(timer.isWarning)
        #expect(log.steps.isEmpty)
        timer.check(at: now.addingTimeInterval(45 * 60))
        #expect(timer.isFallingAsleep)
        await finish(timer)
        #expect(log.steps == ["pause", "displays", "sleep"])
        #expect(timer.countdown == nil && !timer.isFallingAsleep && timer.error == nil)
    }

    @Test func verlängernNimmtWarnungZurück() {
        let timer = makeTimer(Log())
        timer.start(minutes: 30, now: now)
        let late = now.addingTimeInterval(29.5 * 60)
        timer.check(at: late)
        #expect(timer.isWarning)
        timer.extend(now: late)
        #expect(!timer.isWarning)
        #expect(timer.countdown?.remaining(at: late) == 15.5 * 60)
        timer.stop()
    }

    @Test func verpassterZeitpunktLöstMorgensNichtsAus() async {
        let log = Log()
        let timer = makeTimer(log)
        timer.start(minutes: 30, now: now)
        timer.check(at: now.addingTimeInterval(8 * 3600))
        await finish(timer)
        #expect(timer.countdown == nil)
        #expect(log.steps.isEmpty)
    }

    @Test func früherRuhezustandBeendetDenTimer() {
        let timer = makeTimer(Log())
        timer.start(minutes: 30, now: now)
        timer.systemWillSleep()
        #expect(timer.countdown == nil)
    }

    @Test func abbruchStopptAuchDenBegonnenenAblauf() async {
        let log = Log()
        let timer = makeTimer(log)
        timer.start(minutes: 30, now: now)
        timer.check(at: now.addingTimeInterval(30 * 60))
        timer.stop()
        for _ in 0..<200 { await Task.yield() }
        #expect(log.steps.isEmpty)
        #expect(!timer.isFallingAsleep)
    }

    @Test func schläftDerMacWährendDerPauseEinFolgtKeinZweitesMal() async {
        let log = Log()
        let timer = makeTimer(log)
        timer.actions.pauseMedia = { [weak timer] in timer?.systemWillSleep() }
        timer.start(minutes: 30, now: now)
        timer.check(at: now.addingTimeInterval(30 * 60))
        await finish(timer)
        #expect(log.steps.isEmpty)
        #expect(timer.error == nil && !timer.isFallingAsleep)
    }

    @Test func wiederholtUndMeldetFehler() async {
        let log = Log()
        let timer = makeTimer(log, sleepError: "verweigert")
        timer.start(minutes: 30, now: now)
        timer.check(at: now.addingTimeInterval(30 * 60))
        await finish(timer)
        #expect(log.steps.filter { $0 == "sleep" }.count == 3)
        #expect(log.steps.filter { $0 == "pause" }.count == 1)
        #expect(timer.error == "verweigert")
    }

    @Test func schläftDerMacVorDemAblaufEinFolgtKeinZweitesMal() async {
        let log = Log()
        let timer = makeTimer(log)
        timer.start(minutes: 30, now: now)
        timer.check(at: now.addingTimeInterval(30 * 60))
        timer.systemWillSleep()
        await finish(timer)
        #expect(!log.steps.contains("sleep"))
        #expect(timer.error == nil && !timer.isFallingAsleep)
    }
}
