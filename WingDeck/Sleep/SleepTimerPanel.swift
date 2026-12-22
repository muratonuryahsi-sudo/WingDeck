//
//  SleepTimerPanel.swift
//  WingDeck
//
//  Dialog des Schlaf-Timers und seine Taste in der schwebenden Leiste.
//

import SwiftUI

/// Mond in der Leiste. Bei laufendem Timer wird daraus eine Kapsel mit der Restzeit.
struct SleepTimerBarButton: View {
    static let activeWidth: CGFloat = 96

    @Environment(SleepTimer.self) private var timer
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: timer.countdown == nil ? "moon.fill" : "moon.zzz.fill")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(tint ?? .white.opacity(0.82))
                if let countdown = timer.countdown {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(SleepCountdown.shortLabel(countdown.remaining(at: context.date)))
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
            }
            .frame(width: timer.countdown == nil ? size : Self.activeWidth, height: size)
            .background { if let tint { Capsule().fill(tint.opacity(0.24)) } }
            .contentShape(Capsule())
            .floatingGlass(in: Capsule(), interactive: true)
        }
        .buttonStyle(.pressable)
        .animation(DeckMotion.snappy, value: timer.countdown == nil)
        .animation(DeckMotion.snappy, value: timer.isWarning)
        .help("Schlaf-Timer")
        .accessibilityLabel("Schlaf-Timer")
        .accessibilityValue(timer.countdown.map { "Ruhezustand um \($0.endsAt.formatted(.dateTime.hour().minute()))" } ?? "Aus")
    }

    private var tint: Color? {
        guard timer.countdown != nil else { return nil }
        return timer.isWarning ? WidgetPalette.orange : SleepTimerPanel.accent
    }
}

struct SleepTimerPanel: View {
    /// Helles Indigo, auf der dunklen Fläche besser lesbar als die Palettenfarbe.
    static let accent = Color(red: 0.62, green: 0.60, blue: 1)

    @Environment(SleepTimer.self) private var timer
    @AppStorage("sleepTimer.customMinutes") private var customMinutes = 1
    let dismiss: () -> Void

    var body: some View {
        ZStack {
            DialogScrim(onTap: dismiss)
            VStack(spacing: 20) {
                header
                Group {
                    if timer.isFallingAsleep {
                        fallingAsleep
                    } else if let countdown = timer.countdown {
                        running(countdown)
                    } else {
                        presets
                    }
                }
                .transition(.opacity)
            }
            .padding(22)
            .frame(width: 420)
            .dialogPanel(accent: timer.isWarning ? WidgetPalette.orange : Self.accent)
            .padding(24)
            .animation(DeckMotion.present, value: timer.countdown == nil)
            .animation(DeckMotion.present, value: timer.isFallingAsleep)
        }
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "moon.zzz.fill").font(.title2).foregroundStyle(Self.accent)
            Text("Schlaf-Timer").font(.system(size: 21, weight: .bold, design: .rounded))
            Spacer()
            RoundIconButton(symbol: "xmark", label: "Schließen", action: dismiss)
                .keyboardShortcut(.cancelAction)
        }
    }

    // MARK: - Dauer wählen

    private var presets: some View {
        VStack(spacing: 16) {
            // Uhrzeiten auf den Tasten laufen mit, solange der Dialog offen ist.
            TimelineView(.everyMinute) { _ in
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(SleepTimer.presets, id: \.self) { presetButton($0) }
                }
            }
            customRow
            if let error = timer.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(WidgetPalette.orange)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Danach pausiert das Video, die Bildschirme gehen aus und der Mac schläft.")
                    .font(.system(size: 13))
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func presetButton(_ minutes: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let end = Date().addingTimeInterval(TimeInterval(minutes * 60)).formatted(.dateTime.hour().minute())
        return Button {
            timer.start(minutes: minutes)
        } label: {
            VStack(spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(minutes)").font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("Min").font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.7))
                }
                Text("bis \(end)")
                    .font(.system(size: 12, weight: .medium)).monospacedDigit()
                    .foregroundStyle(Self.accent)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 84)
            .background(.white.opacity(0.07), in: shape)
            .overlay(shape.strokeBorder(.white.opacity(0.06), lineWidth: 0.75))
            .contentShape(shape)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("\(minutes) Minuten, bis \(end)")
    }

    /// Eigene Zeit: antippen oder gedrückt halten zum Verstellen, dann starten.
    private var customRow: some View {
        HStack(spacing: 8) {
            stepButton("minus", label: "Weniger", up: false)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(customMinutes)").font(.system(size: 24, weight: .bold, design: .rounded))
                    .monospacedDigit().contentTransition(.numericText(value: Double(customMinutes)))
                Text("Min").font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity)
            .animation(DeckMotion.snappy, value: customMinutes)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Eigene Zeit: \(customMinutes) Minuten")
            stepButton("plus", label: "Mehr", up: true)
            DialogButton(title: "Starten", fill: Self.accent.opacity(0.24), foreground: Self.accent) {
                timer.start(minutes: customMinutes)
            }
            .frame(width: 118)
        }
        .padding(8)
        .background(.white.opacity(0.07), in: .rect(cornerRadius: 20, style: .continuous))
    }

    private func stepButton(_ symbol: String, label: String, up: Bool) -> some View {
        let next = SleepTimer.customStep(from: customMinutes, up: up)
        return RoundIconButton(symbol: symbol, label: label, size: 44) { customMinutes = next }
            .buttonRepeatBehavior(.enabled)
            .disabled(next == customMinutes)
    }

    // MARK: - Läuft

    private func running(_ countdown: SleepCountdown) -> some View {
        let tint = timer.isWarning ? WidgetPalette.orange : Self.accent
        return VStack(spacing: 20) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                ZStack {
                    Circle().stroke(tint.opacity(0.18), lineWidth: 12)
                    Circle()
                        .trim(from: 0, to: countdown.fraction(at: context.date))
                        .stroke(tint, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 4) {
                        Text(DeckTimerFormat.remaining(countdown.remaining(at: context.date)))
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text("bis \(countdown.endsAt.formatted(.dateTime.hour().minute()))")
                            .font(.system(size: 14, weight: .medium)).monospacedDigit()
                            .foregroundStyle(WidgetPalette.secondaryText)
                    }
                    .padding(.horizontal, 22)
                }
                .frame(width: 196, height: 196)
            }
            .animation(DeckMotion.snappy, value: timer.isWarning)

            Text(timer.isWarning ? "Noch wach? Dann verlängern." : "Video, Bildschirme und Mac gehen dann aus.")
                .font(.system(size: 13))
                .foregroundStyle(timer.isWarning ? .white : WidgetPalette.secondaryText)

            HStack(spacing: 10) {
                DialogButton(title: "Timer beenden") { timer.stop() }
                DialogButton(title: "\(SleepTimer.extensionMinutes) Min länger", symbol: "plus", fill: tint.opacity(0.24), foreground: tint) {
                    timer.extend()
                }
            }
        }
    }

    private var fallingAsleep: some View {
        VStack(spacing: 14) {
            Image(systemName: "moon.stars.fill")
                .font(.system(size: 46))
                .foregroundStyle(Self.accent)
            Text("Gute Nacht").font(.system(size: 22, weight: .bold, design: .rounded))
            DialogButton(title: "Abbrechen") { timer.stop() }
                .padding(.top, 8)
        }
        .padding(.top, 10)
    }
}
