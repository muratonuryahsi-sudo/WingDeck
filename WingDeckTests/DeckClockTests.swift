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
        for width: CGFloat in [592, 720, 944, 1032, 1244] {
            let layout = ClockLayout(contentWidth: width)
            let free = max(0, (width - layout.barInset - 710) / 2) + layout.barInset
            #expect(free >= layout.width + 12)
        }
    }
}
