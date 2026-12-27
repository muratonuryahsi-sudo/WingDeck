//
//  StudySections.swift
//  WingDeck
//
//  Seite „Studium“: Heute (Aufgabe, Countdown, Urteil), Plan (Woche und ganzer Weg), Fortschritt (Stand je Thema).
//

import AppKit
import SwiftUI

extension StudyDay.Kind {
    var color: Color {
        switch self {
        case .work: WidgetPalette.blue
        case .block: WidgetPalette.purple
        case .free: Color(white: 0.62)
        case .project: WidgetPalette.orange
        case .exam: WidgetPalette.red
        case .other: WidgetPalette.secondaryText
        }
    }
}

private enum StudyFormat {
    static let locale = Locale(identifier: "de_DE")

    static func weekday(_ date: Date) -> String { date.formatted(.dateTime.weekday(.abbreviated).locale(locale)) }
    static func short(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated).locale(locale)) }
    static func long(_ date: Date) -> String { date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale)) }
    static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded())) %" }
    static func days(_ count: Int) -> String { count == 1 ? "1 Tag" : "\(count) Tage" }
}

/// Karte mit Überschrift; füllt im Querformat die Höhe der Nachbarkarten.
private struct StudyCard<Content: View>: View {
    var title: String? = nil
    var tint: Color? = nil
    @ViewBuilder let content: Content
    @Environment(\.widgetGrid) private var grid

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(WidgetPalette.secondaryText)
            }
            content
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .cardSurface(radius: grid.cornerRadius, tint: tint)
    }
}

/// Hinweis, solange noch kein Plan geladen ist.
private struct StudySetupNotice: View {
    @Environment(StudyStore.self) private var store

    var body: some View {
        WidgetSectionNotice(
            symbol: store.isConfigured ? "wifi.slash" : "link", color: WidgetPalette.orange,
            text: store.isConfigured
                ? (store.isOffline ? "Lernserver nicht erreichbar. Sobald er läuft, erscheint hier der Plan." : "Plan wird geladen …")
                : "Adresse des Lernservers unter Einstellungen → Verbindungen eintragen."
        )
    }
}

private struct DoneButton: View {
    let tag: String
    @Environment(StudyStore.self) private var store

    var body: some View {
        let done = StudyMath.isDone(tag, in: store.entries)
        CapsuleButton(title: done ? "Erledigt" : "Als erledigt abhaken", symbol: done ? "checkmark.circle.fill" : "circle",
                      background: done ? WidgetPalette.green.opacity(0.28) : .white.opacity(0.14)) {
            Task { await store.setDone(tag, !done) }
        }
        .accessibilityAddTraits(done ? .isSelected : [])
    }
}

private struct KindBadge: View {
    let kind: StudyDay.Kind

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(kind.color).frame(width: 8, height: 8)
            Text(kind.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
        }
    }
}

// MARK: - Heute

struct StudyTodaySection: View {
    @Environment(StudyStore.self) private var store
    @Environment(\.widgetGrid) private var grid

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            let now = store.referenceDate()
            if store.plan.isEmpty || store.courses.isEmpty {
                StudySetupNotice()
            } else if grid.orientation == .landscape {
                HStack(spacing: grid.spacing) {
                    today(now).frame(width: grid.frame(for: .medium).width)
                    verdict(now)
                    countdown(now)
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: grid.spacing) {
                    today(now).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: grid.spacing) {
                        verdict(now)
                        countdown(now)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(width: grid.contentWidth, alignment: .leading)
        .onScrollVisibilityChange(threshold: 0.1) { visible in
            if visible { Task { await store.refresh() } }
        }
    }

    private func today(_ now: Date) -> some View {
        let tag = StudyMath.tag(now)
        let day = store.plan.first { $0.tag == tag }
        let next = store.plan.first { $0.tag > tag && !$0.text.isEmpty }
        return StudyCard(tint: day?.art.color) {
            HStack {
                if let day { KindBadge(kind: day.art) }
                Spacer()
                Text(StudyFormat.long(now)).font(.system(size: 13)).foregroundStyle(WidgetPalette.secondaryText)
            }
            Text(day.map { $0.text.isEmpty ? "Heute frei" : $0.text } ?? "Heute steht nichts im Plan")
                .font(.system(size: 25, weight: .bold))
                .lineLimit(4).minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true)
            dueLine(now)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                if let url = store.baseURL {
                    CapsuleButton(title: "Lernseite öffnen", symbol: "arrow.up.right", background: WidgetPalette.indigo.opacity(0.85)) {
                        NSWorkspace.shared.open(url)
                    }
                }
                if let day, !day.text.isEmpty { DoneButton(tag: tag) }
            }
            if let next, let date = StudyMath.date(next.tag) {
                Text("Danach, \(StudyFormat.weekday(date)) \(StudyFormat.short(date)): \(next.text)")
                    .font(.system(size: 13)).foregroundStyle(WidgetPalette.secondaryText).lineLimit(2)
            }
        }
    }

    private func dueLine(_ now: Date) -> some View {
        let due = store.courses.map { ($0.kurz, StudyMath.dueCount($0, entries: store.entries, now: now)) }.filter { $0.1 > 0 }
        return Label(due.isEmpty ? "Keine Wiederholung fällig"
                         : "Wiederholen: " + due.map { "\($0.1) × \($0.0)" }.joined(separator: ", "),
                     systemImage: due.isEmpty ? "checkmark" : "arrow.triangle.2.circlepath")
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(due.isEmpty ? WidgetPalette.secondaryText : .white)
    }

    private func verdict(_ now: Date) -> some View {
        let pace = StudyMath.pace(store.plan, entries: store.entries, now: now)
        let accuracy = StudyMath.accuracy(store.entries, now: now)
        let (title, text, color): (String, String, Color) = switch pace {
        case .notStarted: ("Bereit", "Der erste Lernblock steht noch bevor.", WidgetPalette.cyan)
        case .onTrack: ("Im Plan", "Alle bisherigen Lerntage sind erledigt.", WidgetPalette.green)
        case .behind(1): ("Knapp dahinter", "1 Lerntag ist noch offen.", WidgetPalette.orange)
        case .behind(let open): (open < 3 ? "Knapp dahinter" : "Im Rückstand", "\(open) Lerntage sind noch offen.",
                                 open < 3 ? WidgetPalette.orange : WidgetPalette.red)
        }
        return StudyCard(title: "Wie läuft es?", tint: color) {
            Text(title).font(.system(size: 24, weight: .bold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
            Text(text).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            // Unter fünf Aufgaben sagt eine Quote nichts aus.
            if accuracy.total >= 5 {
                Text(StudyFormat.percent(Double(accuracy.right) / Double(accuracy.total)))
                    .font(.system(size: 22, weight: .bold)).monospacedDigit()
                Text("richtig ohne Hilfe, \(accuracy.total) Aufgaben in 7 Tagen")
                    .font(.system(size: 13)).foregroundStyle(WidgetPalette.secondaryText).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Trefferquote ab 5 Aufgaben pro Woche, bisher \(accuracy.total).")
                    .font(.system(size: 13)).foregroundStyle(WidgetPalette.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func countdown(_ now: Date) -> some View {
        let exams = store.courses.compactMap { course in
            StudyMath.daysUntil(course.klausur, now: now).map { (course, $0) }
        }.filter { $0.1 >= 0 }.sorted { $0.1 < $1.1 }
        return StudyCard(title: "Klausuren") {
            if let first = exams.first {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(first.1)").font(.system(size: 52, weight: .bold, design: .rounded)).monospacedDigit()
                    Text(first.1 == 1 ? "Tag" : "Tage").font(.system(size: 18, weight: .semibold))
                }
                Text("bis \(first.0.kurz)" + (StudyMath.date(first.0.klausur).map { ", \(StudyFormat.weekday($0)) \(StudyFormat.short($0))" } ?? ""))
                    .font(.system(size: 14)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                ForEach(exams.dropFirst(), id: \.0.id) { course, days in
                    HStack {
                        Text(course.kurz)
                        Spacer()
                        Text(StudyFormat.days(days)).monospacedDigit()
                    }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(WidgetPalette.secondaryText).lineLimit(1)
                }
            } else {
                Text("Keine Klausur mehr offen").font(.system(size: 18, weight: .bold))
            }
        }
    }
}

// MARK: - Plan

struct StudyPlanSection: View {
    @Environment(StudyStore.self) private var store
    @Environment(\.widgetGrid) private var grid
    /// Angetippter Tag; nil zeigt heute.
    @State private var selected: String?

    var body: some View {
        // Minütlich, damit Tagesmarkierung und Diagramme nach Mitternacht stimmen.
        TimelineView(.periodic(from: .now, by: 60)) { _ in content(store.referenceDate()) }
    }

    @ViewBuilder
    private func content(_ now: Date) -> some View {
        let today = StudyMath.tag(now)
        let current = selected ?? today
        let anchor = StudyMath.date(current) ?? now
        let week = StudyMath.week(containing: anchor, plan: store.plan)

        if store.plan.isEmpty {
            StudySetupNotice()
        } else {
            StudyCard {
                HStack(spacing: 10) {
                    if let first = week.first, let last = week.last {
                        Text("\(StudyFormat.short(first.date)) bis \(StudyFormat.short(last.date))")
                            .font(.system(size: 18, weight: .bold))
                    }
                    Spacer()
                    if !week.contains(where: { $0.tag == today }) {
                        CapsuleButton(title: "Heute") { select(nil) }
                    }
                    RoundIconButton(symbol: "chevron.left", label: "Vorherige Woche", size: 34) { move(anchor, by: -7) }
                    RoundIconButton(symbol: "chevron.right", label: "Nächste Woche", size: 34) { move(anchor, by: 7) }
                }
                if grid.orientation == .landscape {
                    HStack(spacing: 10) { ForEach(week) { column($0, today: today, current: current) } }
                } else {
                    VStack(spacing: 8) { ForEach(week) { row($0, today: today, current: current) } }
                }
                if let slot = week.first(where: { $0.tag == current }) { detail(slot) }
                wholePath(today: today, current: current)
            }
            .frame(width: grid.contentWidth)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func select(_ tag: String?) {
        withAnimation(DeckMotion.snappy) { selected = tag }
    }

    private func move(_ anchor: Date, by days: Int) {
        guard let date = Calendar.current.date(byAdding: .day, value: days, to: anchor) else { return }
        select(StudyMath.tag(date))
    }

    private func column(_ slot: StudyMath.Slot, today: String, current: String) -> some View {
        dayButton(slot, today: today, current: current) {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(StudyFormat.weekday(slot.date)).font(.system(size: 13, weight: .semibold))
                    Spacer()
                    check(slot)
                }
                Text(slot.date.formatted(.dateTime.day())).font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
                Text(text(slot)).font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.78))
                    .multilineTextAlignment(.leading).lineLimit(5)
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 158, maxHeight: 158, alignment: .topLeading)
        }
    }

    private func row(_ slot: StudyMath.Slot, today: String, current: String) -> some View {
        dayButton(slot, today: today, current: current) {
            HStack(spacing: 12) {
                Text("\(StudyFormat.weekday(slot.date)) \(slot.date.formatted(.dateTime.day()))")
                    .font(.system(size: 15, weight: .bold)).monospacedDigit().frame(width: 58, alignment: .leading)
                Text(text(slot)).font(.system(size: 14)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                Spacer(minLength: 0)
                check(slot)
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
        }
    }

    private func dayButton(_ slot: StudyMath.Slot, today: String, current: String,
                           @ViewBuilder label: () -> some View) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let color = slot.day?.art.color ?? .white
        return Button { select(slot.tag) } label: {
            label()
                .background(color.opacity(slot.day == nil ? 0.04 : (slot.tag == current ? 0.34 : 0.17)), in: shape)
                .overlay(shape.strokeBorder(slot.tag == today ? .white.opacity(0.9) : .clear, lineWidth: 1.5))
                .contentShape(shape)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("\(StudyFormat.long(slot.date)): \(slot.day?.art.title ?? ""), \(text(slot))")
        .accessibilityAddTraits(slot.tag == current ? .isSelected : [])
    }

    private func text(_ slot: StudyMath.Slot) -> String {
        guard let day = slot.day else { return "" }
        return day.text.isEmpty ? "Frei" : day.text
    }

    @ViewBuilder
    private func check(_ slot: StudyMath.Slot) -> some View {
        if StudyMath.isDone(slot.tag, in: store.entries) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(WidgetPalette.green)
        }
    }

    private func detail(_ slot: StudyMath.Slot) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 12) {
                    Text(StudyFormat.long(slot.date)).font(.system(size: 14, weight: .semibold))
                    if let day = slot.day { KindBadge(kind: day.art) }
                }
                Text(slot.day == nil ? "Außerhalb des Plans" : text(slot))
                    .font(.system(size: 16)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let day = slot.day, !day.text.isEmpty { DoneButton(tag: day.tag) }
        }
        .padding(.top, 4)
    }

    /// Alle Plantage als schmale Balken: wo stehe ich, wie viel liegt noch vor mir?
    private func wholePath(today: String, current: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(store.plan, id: \.tag) { day in
                    let done = StudyMath.isDone(day.tag, in: store.entries)
                    Button { select(day.tag) } label: {
                        RoundedRectangle(cornerRadius: 2.5)
                            .fill(done ? WidgetPalette.green : day.art.color.opacity(day.tag < today ? 0.35 : 0.8))
                            .frame(maxWidth: .infinity)
                            .frame(height: day.art == .exam ? 30 : (day.art == .free || day.art == .work ? 12 : 21))
                            .overlay(alignment: .bottom) {
                                if day.tag == today || day.tag == current {
                                    Capsule().fill(.white.opacity(day.tag == today ? 1 : 0.5)).frame(height: 3).offset(y: 6)
                                }
                            }
                            .frame(height: 30, alignment: .bottom)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHidden(true)
                }
            }
            .padding(.bottom, 7)
            HStack(spacing: 16) {
                ForEach([StudyDay.Kind.block, .work, .free, .project, .exam].filter { kind in store.plan.contains { $0.art == kind } },
                        id: \.self) { KindBadge(kind: $0) }
                HStack(spacing: 6) {
                    Circle().fill(WidgetPalette.green).frame(width: 8, height: 8)
                        .overlay(Image(systemName: "checkmark").font(.system(size: 5, weight: .black)).foregroundStyle(.black))
                    Text("Erledigt").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.top, 6)
    }
}

// MARK: - Fortschritt

struct StudyProgressSection: View {
    @Environment(StudyStore.self) private var store
    @Environment(\.widgetGrid) private var grid
    @State private var courseID: String?

    var body: some View {
        // Minütlich, damit Tagesmarkierung und Diagramme nach Mitternacht stimmen.
        TimelineView(.periodic(from: .now, by: 60)) { _ in content(store.referenceDate()) }
    }

    @ViewBuilder
    private func content(_ now: Date) -> some View {
        if let course = store.courses.first(where: { $0.id == courseID }) ?? store.courses.first {
            let entries = store.entries
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    ForEach(store.courses) { item in
                        CapsuleButton(title: item.kurz, background: item.id == course.id ? .white : .white.opacity(0.14),
                                      foreground: item.id == course.id ? .black : .white) {
                            withAnimation(DeckMotion.snappy) { courseID = item.id }
                        }
                        .accessibilityAddTraits(item.id == course.id ? .isSelected : [])
                    }
                }
                if grid.orientation == .landscape {
                    HStack(spacing: grid.spacing) {
                        topics(course, entries: entries, now: now)
                        VStack(spacing: grid.spacing) {
                            activity(entries, now: now)
                            habits(entries)
                        }
                        .frame(width: grid.columnWidth * 1.2)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } else {
                    topics(course, entries: entries, now: now).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: grid.spacing) {
                        activity(entries, now: now)
                        habits(entries)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: grid.contentWidth, alignment: .leading)
        } else {
            StudySetupNotice()
        }
    }

    private func topics(_ course: StudyCourse, entries: [StudyEntry], now: Date) -> some View {
        StudyCard {
            HStack(spacing: 18) {
                let readiness = StudyMath.readiness(course, entries: entries, now: now)
                ZStack {
                    Circle().stroke(.white.opacity(0.10), lineWidth: 9)
                    Circle().trim(from: 0, to: readiness ?? 0)
                        .stroke(WidgetPalette.green, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(DeckMotion.value, value: readiness)
                    Text(readiness.map(StudyFormat.percent) ?? "–").font(.system(size: 18, weight: .bold, design: .rounded)).monospacedDigit()
                }
                .frame(width: 82, height: 82)
                VStack(alignment: .leading, spacing: 4) {
                    Text(course.titel).font(.system(size: 20, weight: .bold))
                    Text(readiness == nil ? (course.hinweis ?? "Noch keine Themen")
                             : "Klausurreife: Anteil der Punkte, die sitzen. Aufgaben in Arbeit zählen halb.")
                        .font(.system(size: 13)).foregroundStyle(WidgetPalette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(course.themen) { topic in
                topicRow(topic, course: course, entries: entries, now: now)
            }
            if !course.themen.isEmpty {
                HStack(spacing: 16) {
                    legend("sitzt (3 Tage richtig)", WidgetPalette.green)
                    legend("in Arbeit", WidgetPalette.purple)
                    legend("offener Fehler", WidgetPalette.red)
                }
                .lineLimit(1).minimumScaleFactor(0.7)
            }
        }
    }

    private func topicRow(_ topic: StudyTopic, course: StudyCourse, entries: [StudyEntry], now: Date) -> some View {
        let progress = StudyMath.progress(topic, of: course, entries: entries, now: now)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(topic.titel).font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(topic.fertig ? .white : WidgetPalette.secondaryText)
                if let points = topic.punkte {
                    Text("~\(points.formatted(.number.locale(StudyFormat.locale))) P").font(.system(size: 13)).foregroundStyle(WidgetPalette.secondaryText)
                }
                Spacer()
                Text(topic.fertig ? "\(progress.solid) / \(progress.total)" : (topic.hinweis ?? "in Vorbereitung"))
                    .font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(WidgetPalette.secondaryText)
            }
            .lineLimit(1)
            GeometryReader { proxy in
                let unit = proxy.size.width / CGFloat(max(1, progress.total))
                HStack(spacing: 0) {
                    WidgetPalette.green.frame(width: unit * CGFloat(progress.solid))
                    WidgetPalette.purple.frame(width: unit * CGFloat(progress.learning))
                    WidgetPalette.red.frame(width: unit * CGFloat(progress.wrong))
                    Spacer(minLength: 0)
                }
                .background(.white.opacity(0.09))
                .clipShape(Capsule())
            }
            .frame(height: 9)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(topic.titel)
        .accessibilityValue(topic.fertig
            ? "\(progress.solid) von \(progress.total) sitzen, \(progress.learning) in Arbeit, \(progress.wrong) offene Fehler"
            : (topic.hinweis ?? "in Vorbereitung"))
    }

    private func legend(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.system(size: 12.5)).foregroundStyle(WidgetPalette.secondaryText)
        }
    }

    private func activity(_ entries: [StudyEntry], now: Date) -> some View {
        let counts = StudyMath.activity(entries, days: 14, now: now)
        let peak = max(1, counts.max() ?? 1)
        return StudyCard(title: "Aufgaben, letzte 14 Tage") {
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(Array(counts.enumerated()), id: \.offset) { index, count in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(count == 0 ? .white.opacity(0.10) : (index == counts.count - 1 ? .white : WidgetPalette.purple))
                        .frame(height: count == 0 ? 4 : max(8, 70 * CGFloat(count) / CGFloat(peak)))
                }
            }
            .frame(height: 70, alignment: .bottom)
            Text("Heute \(counts.last ?? 0), insgesamt \(counts.reduce(0, +))")
                .font(.system(size: 13)).foregroundStyle(WidgetPalette.secondaryText)
        }
        .accessibilityElement(children: .combine)
    }

    private func habits(_ entries: [StudyEntry]) -> some View {
        let causes = StudyMath.causes(entries), mocks = StudyMath.mocks(entries).prefix(3)
        return StudyCard(title: "Woran es hakt") {
            if causes.isEmpty {
                Text("Noch keine Fehlergründe erfasst.").font(.system(size: 14)).foregroundStyle(WidgetPalette.secondaryText)
            }
            ForEach(causes, id: \.title) { cause in
                HStack {
                    Text(cause.title)
                    Spacer()
                    Text("\(cause.count)").monospacedDigit().fontWeight(.semibold)
                }
                .font(.system(size: 14))
            }
            if !mocks.isEmpty {
                Text("Proben").font(.system(size: 14, weight: .semibold)).foregroundStyle(WidgetPalette.secondaryText).padding(.top, 4)
                ForEach(Array(mocks.enumerated()), id: \.offset) { _, mock in
                    HStack {
                        Text(StudyFormat.short(mock.date))
                        Spacer()
                        Text("\(mock.points.formatted(.number.locale(StudyFormat.locale))) / \(mock.of.formatted(.number.locale(StudyFormat.locale)))")
                            .monospacedDigit().fontWeight(.semibold)
                            .foregroundStyle(mock.points >= 0.7 * mock.of ? WidgetPalette.green : WidgetPalette.orange)
                    }
                    .font(.system(size: 14))
                }
            }
        }
    }
}
