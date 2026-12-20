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
            let free = max(0, (width - layout.barInset(onDeck: false) - 710) / 2) + layout.barInset(onDeck: false)
            #expect(free >= layout.width + 12)
            let inset = layout.barInset(onDeck: true)
            let deckFree = max(0, (width - inset - 528) / 2) + inset
            #expect(deckFree >= layout.width + 12)
            if width >= 944 { #expect(inset == 0) }
        }
    }
}
