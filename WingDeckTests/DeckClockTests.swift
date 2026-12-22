import Foundation
import Testing
@testable import WingDeck

struct DeckClockTests {
    @Test func mitternachtUndDatumswechsel() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let midnight = Date(timeIntervalSince1970: 0)
        let before = ClockReading(date: midnight.addingTimeInterval(-1), calendar: calendar)
        #expect(before.hoursMinutes == "23:59")
        #expect(before.seconds == "59")
        #expect(before.dateLabel == "31.12.")
        let after = ClockReading(date: midnight, calendar: calendar)
        #expect(after.hoursMinutes == "00:00")
        #expect(after.seconds == "00")
        #expect(after.weekday == "DO")
        #expect(after.dateLabel == "01.01.")
    }

    @Test func uhrLässtPlatzFürNavigation() {
        // Leiste samt Schlaf-Timer: 38 pt als Mond, breiter mit laufender Restzeit.
        for sleepWidth in [38, SleepTimerBarButton.activeWidth] {
            for width: CGFloat in [592, 720, 944, 1032, 1244] {
                let layout = ClockLayout(contentWidth: width)
                for (onDeck, bar) in [(false, 718 + sleepWidth), (true, 536 + sleepWidth)] {
                    let inset = layout.barInset(onDeck: onDeck, sleepWidth: sleepWidth)
                    #expect(max(0, (width - inset - bar) / 2) + inset >= layout.width + 12)
                    if onDeck, width >= 1244 { #expect(inset == 0) }
                }
            }
        }
    }
}
