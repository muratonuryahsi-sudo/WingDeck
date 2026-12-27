//
//  StudyTests.swift
//  WingDeckTests
//
//  Lernfortschritt: Wiederholungsplan, Stand je Thema, Tempo, Zusammenführen und Adresse.
//

import Foundation
import Testing
@testable import WingDeck

@MainActor
struct StudyTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()
    private var calendar: Calendar { Self.calendar }

    private func date(_ text: String) -> Date { StudyMath.date(text, calendar: calendar)! }
    private func entry(_ day: String, _ type: String = "a/x", right: Bool = true, cause: String? = nil) -> StudyEntry {
        StudyEntry(t: Int64(date(day).timeIntervalSince1970 * 1000), a: type, r: right ? 1 : 0, g: cause)
    }
    private func state(_ entries: [StudyEntry], now: String) -> StudyMath.TypeState {
        StudyMath.state(of: "a/x", in: entries, exam: date("2027-02-03T09:00"), now: date(now), calendar: calendar)
    }

    // MARK: - Wiederholungsplan (gleiche Regeln wie die Lernseite)

    @Test func neuerTypHatKeinenTermin() {
        #expect(state([], now: "2027-01-05T10:00") == .new)
    }

    @Test func richtigeTageVerlängernDenAbstand() {
        let first = entry("2027-01-05T10:00")
        #expect(state([first], now: "2027-01-05T12:00") == .learning(days: 1, due: date("2027-01-07T00:00")))
        // Zweimal am selben Tag zählt nur einmal.
        #expect(state([first, entry("2027-01-05T18:00")], now: "2027-01-05T19:00")
            == .learning(days: 1, due: date("2027-01-07T00:00")))
        let second = entry("2027-01-07T10:00")
        #expect(state([first, second], now: "2027-01-07T12:00") == .learning(days: 2, due: date("2027-01-14T00:00")))
        // Drei getrennte Tage: sitzt. Der nächste Termin liegt nie nach der Schlussrunde (eine Woche vor der Klausur).
        #expect(state([first, second, entry("2027-01-14T10:00")], now: "2027-01-14T12:00")
            == .solid(due: date("2027-01-27T00:00")))
    }

    @Test func fehlerKommtMorgenWiederUndSetztZurück() {
        let entries = [entry("2027-01-05T10:00"), entry("2027-01-07T10:00", right: false)]
        #expect(state(entries, now: "2027-01-07T12:00") == .wrong(due: date("2027-01-08T00:00")))
        #expect(state(entries + [entry("2027-01-08T10:00")], now: "2027-01-08T12:00")
            == .learning(days: 1, due: date("2027-01-10T00:00")))
    }

    @Test func nachDerSchlussrundeKeinTerminMehr() {
        #expect(state([entry("2027-01-28T10:00")], now: "2027-01-28T12:00") == .learning(days: 1, due: nil))
    }

    @Test func fälligeTypenZählenAbHeute() {
        let course = StudyCourse(id: "k", kurz: "K", titel: "K", klausur: "2027-02-03T09:00", hinweis: nil, themen: [
            StudyTopic(id: "a", titel: "A", punkte: 10, fertig: true, hinweis: nil, typen: ["a/x", "a/y"]),
        ])
        let entries = [entry("2027-01-05T10:00"), entry("2027-01-05T10:00", "a/y", right: false)]
        #expect(StudyMath.dueCount(course, entries: entries, now: date("2027-01-05T20:00"), calendar: calendar) == 0)
        #expect(StudyMath.dueCount(course, entries: entries, now: date("2027-01-06T08:00"), calendar: calendar) == 1)
        #expect(StudyMath.dueCount(course, entries: entries, now: date("2027-01-07T08:00"), calendar: calendar) == 2)
    }

    // MARK: - Stand

    @Test func klausurreifeGewichtetNachPunktenUndZähltFehlendeThemenAlsNull() {
        let topics = [
            StudyTopic(id: "a", titel: "A", punkte: 30, fertig: true, hinweis: nil, typen: ["a/x", "a/y"]),
            StudyTopic(id: "b", titel: "B", punkte: 10, fertig: false, hinweis: "folgt", typen: []),
        ]
        let course = StudyCourse(id: "k", kurz: "K", titel: "K", klausur: "2027-02-03T09:00", hinweis: nil, themen: topics)
        let entries = [entry("2027-01-05T10:00"), entry("2027-01-07T10:00"), entry("2027-01-14T10:00"),
                       entry("2027-01-14T10:00", "a/y")]
        let progress = StudyMath.progress(topics[0], of: course, entries: entries, now: date("2027-01-14T12:00"), calendar: calendar)
        #expect(progress == StudyMath.Progress(solid: 1, learning: 1, wrong: 0, new: 0))
        // (1 + 0,5) / 2 = 75 % von 30 der 40 Punkte.
        let readiness = StudyMath.readiness(course, entries: entries, now: date("2027-01-14T12:00"), calendar: calendar)
        #expect(readiness.map { abs($0 - 0.5625) < 0.0001 } == true)
        let empty = StudyCourse(id: "o", kurz: "O", titel: "O", klausur: "2027-02-15T12:00", hinweis: nil, themen: [])
        #expect(StudyMath.readiness(empty, entries: entries, now: date("2027-01-14T12:00"), calendar: calendar) == nil)
    }

    @Test func trefferquoteZähltNurAufgabenDerLetztenSiebenTage() {
        let entries = [entry("2027-01-01T10:00", right: false), entry("2027-01-08T10:00"), entry("2027-01-09T10:00", right: false),
                       entry("2027-01-09T11:00", "tag/2027-01-09"), entry("2027-01-09T11:00", "punkte"),
                       entry("2027-01-09T12:00", "probe/a/k1")]
        let result = StudyMath.accuracy(entries, now: date("2027-01-09T20:00"), calendar: calendar)
        #expect(result.right == 1 && result.total == 2)
        #expect(StudyMath.activity(entries, days: 3, now: date("2027-01-09T20:00"), calendar: calendar) == [0, 1, 1])
    }

    @Test func fehlergründeNachHäufigkeit() {
        let entries = [entry("2027-01-01T10:00", right: false, cause: "f"), entry("2027-01-02T10:00", right: false, cause: "h"),
                       entry("2027-01-03T10:00", right: false, cause: "h")]
        #expect(StudyMath.causes(entries).map(\.title) == ["Rechnen", "Formel oder Tage"])
        #expect(StudyMath.causes(entries).map(\.count) == [2, 1])
    }

    // MARK: - Plan

    private let plan = [
        StudyDay(tag: "2027-01-01", art: .free, text: ""),
        StudyDay(tag: "2027-01-02", art: .block, text: "A"),
        StudyDay(tag: "2027-01-03", art: .block, text: "B"),
        StudyDay(tag: "2027-01-04", art: .work, text: "Kurz"),
        StudyDay(tag: "2027-01-05", art: .exam, text: "Probe"),
        StudyDay(tag: "2027-01-06", art: .block, text: "C"),
    ]

    @Test func tempoZähltNurVergangeneOffeneLerntage() {
        let done = [StudyEntry(t: 1, a: "tag/2027-01-02", r: 1)]
        let today = date("2027-01-06T08:00")
        #expect(StudyMath.pace(plan, entries: done, now: today, calendar: calendar) == .behind(open: 2))
        #expect(StudyMath.pace(plan, entries: done, now: date("2027-01-03T08:00"), calendar: calendar) == .onTrack)
        #expect(StudyMath.pace(plan, entries: [], now: date("2027-01-02T08:00"), calendar: calendar) == .notStarted)
    }

    @Test func abhakenGiltDerNeuesteEintrag() {
        let on = StudyEntry(t: 5, a: "tag/2027-01-02", r: 1), off = StudyEntry(t: 9, a: "tag/2027-01-02", r: 0)
        #expect(StudyMath.isDone("2027-01-02", in: [on]))
        #expect(!StudyMath.isDone("2027-01-02", in: [off, on]))
        #expect(!StudyMath.isDone("2027-01-03", in: [on]))
    }

    @Test func wocheBeginntAmMontagUndFülltLücken() {
        // Der 1. Januar 2027 ist ein Freitag.
        let week = StudyMath.week(containing: date("2027-01-01T10:00"), plan: plan, calendar: calendar)
        #expect(week.count == 7)
        #expect(week.first?.tag == "2026-12-28")
        #expect(week.first?.day == nil)
        #expect(week[4].day?.art == .free)
        #expect(week.last?.day?.text == "B")
    }

    @Test func tageBisZurKlausurNachKalendertagen() {
        #expect(StudyMath.daysUntil("2027-02-03T09:00", now: date("2027-02-02T23:30"), calendar: calendar) == 1)
        #expect(StudyMath.daysUntil("2027-02-03T09:00", now: date("2027-02-03T08:00"), calendar: calendar) == 0)
    }

    // MARK: - Daten

    @Test func zusammenführenVerliertNichtsUndErgänztFehlergrund() {
        let shared = entry("2027-01-05T10:00", right: false)
        var withCause = shared
        withCause.g = "f"
        let other = entry("2027-01-06T10:00")
        let merged = StudyMath.merge([shared], [withCause, other])
        #expect(merged == [withCause, other])
        #expect(StudyMath.missing(from: [shared], in: merged) == [withCause, other])
        #expect(StudyMath.missing(from: merged, in: merged).isEmpty)
    }

    @Test func liestDieDateienDesLernservers() throws {
        let courses = try JSONDecoder().decode([StudyCourse].self, from: Data(#"""
        [{"id":"k","kurz":"K","titel":"Kurs","klausur":"2027-02-03T09:00","hinweis":null,"themen":[
          {"id":"a","titel":"A","punkte":14.5,"fertig":true,"hinweis":null,"typen":["a/x"],"stufen":[{"id":"a/s1","titel":"S","punkte":[2]}]}]}]
        """#.utf8))
        #expect(courses.first?.themen.first?.typen == ["a/x"])
        let days = try JSONDecoder().decode([StudyDay].self, from: Data(
            #"[{"tag":"2027-01-01","art":"block","text":"A"},{"tag":"2027-01-02","art":"neu","text":"B"}]"#.utf8))
        #expect(days.map(\.art) == [.block, .other])
        let entries = try JSONDecoder().decode([StudyEntry].self, from: Data(
            #"[{"t":1798000000000,"a":"a/x","r":1,"k":"a/s1.0","p":3},{"t":1798000000001,"a":"probe/a/k1","r":0,"p":9.5,"m":20}]"#.utf8))
        #expect(entries.last?.m == 20)
        #expect(StudyMath.mocks(entries).first?.points == 9.5)
    }

    @Test func adresseWirdErgänztOderAbgelehnt() {
        #expect(StudyServer.base("rechner.example")?.absoluteString == "http://rechner.example")
        #expect(StudyServer.base(" https://rechner.example/lernen/ ")?.absoluteString == "https://rechner.example/lernen")
        #expect(StudyServer.base("") == nil)
        #expect(StudyServer.base("file:///etc/passwd") == nil)
        #expect(StudyServer.base("--upload-file x") == nil)
    }

    @Test func offlineAbhakenBleibtUndWirdNachgereicht() async {
        let folder = FileManager.default.temporaryDirectory.appending(path: "studium-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = UserDefaults(suiteName: "Studium-\(UUID().uuidString)")!
        let server = FakeStudyServer()
        await server.setOnline(false)
        let store = StudyStore(defaults: defaults, cache: folder.appending(path: "studium.json"), transport: server)
        store.address = "rechner.example"
        await store.setDone("2027-01-02", true)
        #expect(store.isOffline)
        #expect(StudyMath.isDone("2027-01-02", in: store.entries))

        // Neustart ohne Server: Stand kommt aus dem Zwischenspeicher.
        let restarted = StudyStore(defaults: defaults, cache: folder.appending(path: "studium.json"), transport: server)
        #expect(StudyMath.isDone("2027-01-02", in: restarted.entries))

        await server.setOnline(true)
        await restarted.refresh()
        #expect(!restarted.isOffline)
        #expect(await server.posted.map(\.a) == ["tag/2027-01-02"])
        #expect(restarted.plan.count == 1)
    }

    @Test func andererServerBekommtDenAltenStandNicht() async {
        let defaults = UserDefaults(suiteName: "Studium-\(UUID().uuidString)")!
        let server = FakeStudyServer(), other = FakeStudyServer()
        let router = RoutedStudyTransport(routes: ["eins.example": server, "zwei.example": other])
        let store = StudyStore(defaults: defaults, cache: URL(filePath: "/nonexistent/studium.json"), transport: router)
        store.address = "eins.example"
        await store.setDone("2027-01-02", true)
        #expect(await server.posted.count == 1)
        store.address = "zwei.example"
        await store.refresh()
        #expect(await other.posted.isEmpty)
        #expect(store.entries.isEmpty)
    }

    @Test func offlineStandÜberstehtDenServerwechsel() async {
        let defaults = UserDefaults(suiteName: "Studium-\(UUID().uuidString)")!
        let server = FakeStudyServer(), other = FakeStudyServer()
        await server.setOnline(false)
        let router = RoutedStudyTransport(routes: ["eins.example": server, "zwei.example": other])
        let store = StudyStore(defaults: defaults, cache: URL(filePath: "/nonexistent/studium.json"), transport: router)
        store.address = "eins.example"
        await store.setDone("2027-01-02", true)
        store.address = "zwei.example"
        await store.refresh()
        #expect(await other.posted.isEmpty)
        store.address = "eins.example"
        await server.setOnline(true)
        await store.refresh()
        #expect(await server.posted.map(\.a) == ["tag/2027-01-02"])
    }

    @Test func nachDerKlausurIstNichtsMehrFällig() {
        let course = StudyCourse(id: "k", kurz: "K", titel: "K", klausur: "2027-01-10T09:00", hinweis: nil, themen: [
            StudyTopic(id: "a", titel: "A", punkte: 1, fertig: true, hinweis: nil, typen: ["a/x"]),
        ])
        let entries = [StudyEntry(t: Int64(date("2027-01-05T10:00").timeIntervalSince1970 * 1000), a: "a/x", r: 0)]
        #expect(StudyMath.dueCount(course, entries: entries, now: date("2027-01-08T10:00"), calendar: calendar) == 1)
        #expect(StudyMath.dueCount(course, entries: entries, now: date("2027-01-11T10:00"), calendar: calendar) == 0)
    }

    @Test func demoZeigtNieDieEchteAdresse() {
        let defaults = UserDefaults(suiteName: "Studium-\(UUID().uuidString)")!
        defaults.set("geheim.example", forKey: StudyServer.addressKey)
        let store = StudyStore(defaults: defaults, cache: URL(filePath: "/nonexistent/studium.json"), transport: FakeStudyServer())
        store.applyDemo(courses: [], plan: [], entries: [], now: Date())
        #expect(!store.address.contains("geheim"))
        #expect(defaults.string(forKey: StudyServer.addressKey) == "geheim.example")
    }

    @Test func trefferquoteOhneVersucheAusDerZukunft() {
        let entries = [entry("2027-01-05T10:00"), entry("2027-01-09T10:00", right: false)]
        let result = StudyMath.accuracy(entries, now: date("2027-01-05T12:00"), calendar: calendar)
        #expect(result.right == 1 && result.total == 1)
    }

    @Test func demoplanHatJedenTagGenauEinmal() {
        // Zeitraum über das Ende der Sommerzeit am 25. Oktober 2026.
        let plan = DemoData.studyPlan(now: StudyMath.date("2026-10-24T23:30")!)
        #expect(Set(plan.map(\.tag)).count == plan.count)
    }
}

private struct RoutedStudyTransport: StudyTransport {
    let routes: [String: FakeStudyServer]

    func get(_ url: URL) async throws -> Data { try await routes[url.host()!]!.get(url) }
    func post(_ body: Data, to url: URL) async throws { try await routes[url.host()!]!.post(body, to: url) }
}

private actor FakeStudyServer: StudyTransport {
    private var isOnline = true
    private(set) var posted: [StudyEntry] = []

    func setOnline(_ value: Bool) { isOnline = value }

    func get(_ url: URL) async throws -> Data {
        guard isOnline else { throw URLError(.cannotConnectToHost) }
        switch url.lastPathComponent {
        case "stand": return try JSONEncoder().encode(posted)
        case "plan.json": return Data(#"[{"tag":"2027-01-02","art":"block","text":"A"}]"#.utf8)
        default: return Data("[]".utf8)
        }
    }

    func post(_ body: Data, to url: URL) async throws {
        guard isOnline else { throw URLError(.cannotConnectToHost) }
        posted += try JSONDecoder().decode([StudyEntry].self, from: body)
    }
}
