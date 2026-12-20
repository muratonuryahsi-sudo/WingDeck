import SwiftUI

/// Die Uhr liegt außerhalb des wechselnden Seiteninhalts. Nur sie tickt im Sekundentakt.
struct DeckClock: View {
    let layout: ClockLayout

    var body: some View {
        TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: 1)) { context in
            let time = ClockReading(date: context.date)
            HStack(spacing: 12) {
                if layout.showsDate {
                    VStack(spacing: 0) {
                        Text(time.weekday)
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .tracking(1.2)
                            .foregroundStyle(WidgetPalette.cyan)
                        Text(time.dateLabel)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    Capsule().fill(.white.opacity(0.2)).frame(width: 1, height: 24)
                }

                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(time.hoursMinutes)
                        .font(.system(size: layout.showsDate ? 29 : 23, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    if layout.showsSeconds {
                        Text(time.seconds)
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(WidgetPalette.cyan)
                    }
                }
            }
            .monospacedDigit()
            .frame(width: layout.width, height: 42)
            .background(.ultraThinMaterial, in: Capsule())
            .background(Color.black.opacity(0.42), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.15), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.24), radius: 12, y: 5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Uhrzeit")
            .accessibilityValue(Text(context.date, style: .time))
        }
        .allowsHitTesting(false)
    }
}

nonisolated struct ClockLayout {
    let contentWidth: CGFloat
    var showsDate: Bool { contentWidth >= 920 }
    var showsSeconds: Bool { contentWidth >= 700 }
    var width: CGFloat { showsDate ? 196 : (showsSeconds ? 114 : 82) }

    static let deckTabWidth: CGFloat = 156

    /// Die Navigationsleiste bleibt möglichst mittig, ohne die Uhr zu überdecken.
    func barInset(onDeck: Bool) -> CGFloat {
        // Drei Segmente, zwei Zwischenräume, Innenabstand und Einstellungstaste.
        let barWidth = onDeck ? 3 * Self.deckTabWidth + 4 + 10 + 8 + 38 : 710
        let needed = width + 12
        return min(needed, max(0, barWidth + 2 * needed - contentWidth))
    }
}

nonisolated struct ClockReading {
    let hoursMinutes: String
    let seconds: String
    let weekday: String
    let dateLabel: String

    init(date: Date, calendar: Calendar = .autoupdatingCurrent) {
        let parts = calendar.dateComponents([.hour, .minute, .second, .weekday, .day, .month], from: date)
        hoursMinutes = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        seconds = String(format: "%02d", parts.second ?? 0)
        weekday = ["SO", "MO", "DI", "MI", "DO", "FR", "SA"][(parts.weekday ?? 1) - 1]
        dateLabel = String(format: "%02d.%02d.", parts.day ?? 0, parts.month ?? 0)
    }
}
