//
//  DemoData.swift
//  WingDeck
//
//  Neutrale Beispieldaten für den Demomodus (-demo), ohne Helfer, Netzwerk oder private Angaben.
//

import Foundation

/// Erkennung des Startarguments `-demo`.
nonisolated enum DemoMode {
    static func isEnabled(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains("-demo")
    }
}

/// Feste, neutrale Demodaten für alle Bereiche (z. B. für README-Screenshots).
nonisolated enum DemoData {
    static let defaultPricePerKWh = 0.35
    static let demoGitHubViewer = "alex"

    /// Neutrale Beispiel-Unterhaltung für das PR-Detailblatt im Demomodus.
    static func pullRequestComments(for pr: PullRequest) -> [PRComment] {
        let base = pr.createdAt
        return [
            PRComment(id: "\(pr.id)-c1", author: "alex-dev", body: "Sieht gut aus. Kannst du noch einen Test für den leeren Fall ergänzen?",
                      createdAt: base.addingTimeInterval(1_800), kind: .comment),
            PRComment(id: "\(pr.id)-c2", author: "alex-dev", body: "Hier lieber `guard` statt verschachteltem `if`.",
                      createdAt: base.addingTimeInterval(2_000), kind: .inline(path: "Sources/Index.swift", line: 42)),
            PRComment(id: "\(pr.id)-c3", author: pr.author, body: "Erledigt, Test ist drin.",
                      createdAt: base.addingTimeInterval(3_600), kind: .comment),
            PRComment(id: "\(pr.id)-c4", author: "alex-dev", body: "",
                      createdAt: base.addingTimeInterval(4_200), kind: .review(state: "APPROVED")),
        ]
    }

    /// Lesestand der Demo: ein PR ist neu, einer hat Zuwächse, der Rest ist gelesen.
    static func pullRequestSeen(for prs: [PullRequest]) -> [String: PRSeenState] {
        var seen: [String: PRSeenState] = [:]
        for (index, pr) in prs.enumerated() where index != 0 {
            var old = pr
            if index == 1 {
                old.commitCount -= 2
                old.commentCount -= 1
            }
            seen[pr.id] = PRSeenState(old)
        }
        return seen
    }

    static func pullRequests(now: Date = Date()) -> [PullRequest] {
        PullRequestParser.sorted([
            PullRequest(
                repo: "alex/wingdeck",
                number: 42,
                title: "Abschnitt für offene Pull Requests ergänzen",
                url: URL(string: "https://github.com/alex/wingdeck/pull/42")!,
                isDraft: false,
                createdAt: now.addingTimeInterval(-3 * 3600),
                updatedAt: now.addingTimeInterval(-12 * 60),
                additions: 340,
                deletions: 48,
                changedFiles: 6,
                author: "alex",
                headRef: "feature/pull-requests",
                baseRef: "main",
                mergeable: "MERGEABLE",
                mergeStateStatus: "CLEAN",
                reviewDecision: "APPROVED",
                viewerCanUpdate: true,
                reviewRequestedFromViewer: false,
                checksState: "SUCCESS",
                checks: [
                    PullRequest.Check(name: "Build macOS", state: .success),
                    PullRequest.Check(name: "Unit-Tests", state: .success),
                    PullRequest.Check(name: "SwiftLint", state: .success),
                ],
                mergeMethods: [.merge, .squash, .rebase]
            ),
            PullRequest(
                repo: "team-ui/notes-app",
                number: 7,
                title: "Offline-Suche mit Volltextindex beschleunigen",
                url: URL(string: "https://github.com/team-ui/notes-app/pull/7")!,
                isDraft: false,
                createdAt: now.addingTimeInterval(-19 * 3600),
                updatedAt: now.addingTimeInterval(-25 * 60),
                additions: 120,
                deletions: 30,
                changedFiles: 4,
                author: "sam",
                headRef: "feat/search-index",
                baseRef: "main",
                mergeable: "MERGEABLE",
                mergeStateStatus: "BLOCKED",
                reviewDecision: "REVIEW_REQUIRED",
                viewerCanUpdate: true,
                reviewRequestedFromViewer: true,
                checksState: "SUCCESS",
                checks: [
                    PullRequest.Check(name: "Tests", state: .success),
                    PullRequest.Check(name: "Formatierung", state: .success),
                ],
                mergeMethods: [.squash, .rebase]
            ),
            PullRequest(
                repo: "alex/cli-tools",
                number: 19,
                title: "Export-Befehl um JSON-Ausgabe erweitern",
                url: URL(string: "https://github.com/alex/cli-tools/pull/19")!,
                isDraft: false,
                createdAt: now.addingTimeInterval(-5 * 3600),
                updatedAt: now.addingTimeInterval(-4 * 60),
                additions: 84,
                deletions: 12,
                changedFiles: 3,
                author: "alex",
                headRef: "feat/json-export",
                baseRef: "main",
                mergeable: "MERGEABLE",
                mergeStateStatus: "CLEAN",
                reviewDecision: nil,
                viewerCanUpdate: true,
                reviewRequestedFromViewer: false,
                checksState: "PENDING",
                checks: [
                    PullRequest.Check(name: "Build", state: .success),
                    PullRequest.Check(name: "Integrationstests", state: .pending),
                ],
                mergeMethods: [.squash]
            ),
            PullRequest(
                repo: "team-ui/design-kit",
                number: 104,
                title: "Farbpalette für Hochkontrastmodus anpassen",
                url: URL(string: "https://github.com/team-ui/design-kit/pull/104")!,
                isDraft: false,
                createdAt: now.addingTimeInterval(-2 * 86_400),
                updatedAt: now.addingTimeInterval(-2 * 3600),
                additions: 46,
                deletions: 29,
                changedFiles: 5,
                author: "robin",
                headRef: "fix/contrast-tokens",
                baseRef: "main",
                mergeable: "MERGEABLE",
                mergeStateStatus: "UNSTABLE",
                reviewDecision: "CHANGES_REQUESTED",
                viewerCanUpdate: true,
                reviewRequestedFromViewer: false,
                checksState: "FAILURE",
                checks: [
                    PullRequest.Check(name: "Build", state: .success),
                    PullRequest.Check(name: "Snapshot-Tests", state: .failure),
                ],
                mergeMethods: [.merge, .squash]
            ),
        ])
    }

    static func agentSessions(now: Date = Date()) -> [AgentSession] {
        let claudeMainID = "demo-claude-dashboard"
        return [
            AgentSession(
                id: "demo-claude-api",
                tool: .claude,
                parentID: nil,
                title: "API-Client refaktorieren",
                role: nil,
                model: "Opus 5.5",
                effort: "high",
                project: "App-Core",
                projectPath: "/demo/App-Core",
                isDelegated: false,
                state: .waiting,
                activity: "Führt Tests aus",
                activities: [
                    AgentActivity(id: "d1-1", timestamp: now.addingTimeInterval(-50), tool: "Bash", input: ["command": "swift test --filter ClientTests"]),
                    AgentActivity(id: "d1-2", timestamp: now.addingTimeInterval(-120), tool: "Edit", input: ["file_path": "APIClient.swift"]),
                    AgentActivity(id: "d1-3", timestamp: now.addingTimeInterval(-210), tool: "Read", input: ["file_path": "RetryPolicy.swift"]),
                ],
                startedAt: now.addingTimeInterval(-18 * 60),
                updatedAt: now.addingTimeInterval(-45)
            ),
            AgentSession(
                id: claudeMainID,
                tool: .claude,
                parentID: nil,
                title: "Widget-Layout erweitern",
                role: nil,
                model: "Sonnet 4.6",
                effort: "medium",
                project: "Dashboard",
                projectPath: "/demo/Dashboard",
                isDelegated: false,
                state: .working,
                activity: "Bearbeitet AgentsSection.swift",
                activities: [
                    AgentActivity(id: "d2-1", timestamp: now.addingTimeInterval(-6), tool: "Edit", input: ["file_path": "AgentsSection.swift"]),
                    AgentActivity(id: "d2-2", timestamp: now.addingTimeInterval(-35), tool: "Read", input: ["file_path": "WidgetCard.swift"]),
                    AgentActivity(id: "d2-3", timestamp: now.addingTimeInterval(-90), tool: "Bash", input: ["command": "xcodebuild test"]),
                    AgentActivity(id: "d2-4", timestamp: now.addingTimeInterval(-180), tool: "Grep", input: ["pattern": "DeckSection"]),
                ],
                startedAt: now.addingTimeInterval(-12 * 60),
                updatedAt: now.addingTimeInterval(-5)
            ),
            AgentSession(
                id: "demo-claude-sub-explore",
                tool: .claude,
                parentID: claudeMainID,
                title: "Komponenten prüfen",
                role: "Explore",
                model: "Haiku 4.5",
                effort: nil,
                project: "Dashboard",
                projectPath: "/demo/Dashboard",
                isDelegated: false,
                state: .working,
                activity: "Liest DetailSheet.swift",
                activities: [
                    AgentActivity(id: "d3-1", timestamp: now.addingTimeInterval(-10), tool: "Read", input: ["file_path": "DetailSheet.swift"]),
                    AgentActivity(id: "d3-2", timestamp: now.addingTimeInterval(-42), tool: "Glob", input: ["pattern": "Widgets/*.swift"]),
                ],
                startedAt: now.addingTimeInterval(-4 * 60),
                updatedAt: now.addingTimeInterval(-9)
            ),
            AgentSession(
                id: "demo-codex-delegated",
                tool: .codex,
                parentID: nil,
                title: "Delegiert · G-016 Parser-Tests ergänzen",
                role: "Delegiert",
                model: "GPT-6 Luna",
                effort: "high",
                project: "Dashboard-tests",
                projectPath: "/demo/Dashboard-tests",
                isDelegated: true,
                state: .working,
                activity: "Führt Tests aus",
                activities: [
                    AgentActivity(id: "d4-1", timestamp: now.addingTimeInterval(-12), tool: "Shell", input: ["command": "swift test"]),
                    AgentActivity(id: "d4-2", timestamp: now.addingTimeInterval(-55), tool: "Patch", input: ["file_path": "AgentTests.swift"]),
                ],
                startedAt: now.addingTimeInterval(-6 * 60),
                updatedAt: now.addingTimeInterval(-12)
            ),
            AgentSession(
                id: "demo-local-log",
                tool: .local,
                parentID: claudeMainID,
                title: "Fehler im Log nach Ursache gruppieren",
                model: "Bonsai 27B",
                project: "Dashboard",
                projectPath: "/demo/Dashboard",
                launcher: .claude,
                modelEmblem: "bonsai",
                state: .working,
                activity: "Teil 3/8 · 1.240 Token · 45 Token/s",
                activities: [
                    AgentActivity(id: "d7-1", timestamp: now.addingTimeInterval(-2), tool: "", summary: "Teil 3/8 · 1.240 Token · 45 Token/s"),
                ],
                startedAt: now.addingTimeInterval(-80),
                updatedAt: now.addingTimeInterval(-2)
            ),
            AgentSession(
                id: "demo-agy-research",
                tool: .antigravity,
                parentID: nil,
                title: "Architektur-Übersicht erstellen",
                role: "research",
                model: "Gemini 4 Hydrogen",
                effort: "xhigh",
                project: "Doku-Portal",
                projectPath: "/demo/Doku-Portal",
                isDelegated: false,
                state: .working,
                activity: "Liest architektur.md",
                activities: [
                    AgentActivity(id: "d5-1", timestamp: now.addingTimeInterval(-8), tool: "view_file", input: ["AbsolutePath": "architektur.md"]),
                    AgentActivity(id: "d5-2", timestamp: now.addingTimeInterval(-60), tool: "search_web", input: [:]),
                ],
                startedAt: now.addingTimeInterval(-9 * 60),
                updatedAt: now.addingTimeInterval(-8)
            ),
            AgentSession(
                id: "demo-copilot-finished",
                tool: .copilot,
                parentID: nil,
                title: "Lint-Skript ergänzen",
                role: nil,
                model: "GPT-5.3 Codex",
                effort: nil,
                project: "CLI-Tools",
                projectPath: "/demo/CLI-Tools",
                isDelegated: false,
                state: .finished,
                activity: "Bearbeitet lint.sh",
                activities: [
                    AgentActivity(id: "d6-1", timestamp: now.addingTimeInterval(-180), tool: "Edit", input: ["file_path": "lint.sh"]),
                    AgentActivity(id: "d6-2", timestamp: now.addingTimeInterval(-240), tool: "Bash", input: ["command": "shellcheck lint.sh"]),
                ],
                startedAt: now.addingTimeInterval(-22 * 60),
                updatedAt: now.addingTimeInterval(-180)
            ),
        ]
    }

    static func systemSnapshot() -> SystemSnapshot {
        SystemSnapshot(
            cpuUsage: 0.15,
            memoryUsedBytes: 12_600_000_000,
            memoryTotalBytes: 16_000_000_000,
            volumes: [
                VolumeStat(
                    name: "Macintosh HD",
                    totalBytes: 256_000_000_000,
                    availableBytes: 19_000_000_000,
                    isInternal: true
                ),
                VolumeStat(
                    name: "Backup-SSD",
                    totalBytes: 1_000_000_000_000,
                    availableBytes: 640_000_000_000,
                    isInternal: false
                ),
            ],
            battery: BatteryStat(level: 0.80, isCharging: true, isOnPowerAdapter: true),
            networkDown: 1_100_000,
            networkUp: 17_000,
            uptime: 3 * 86_400 + 4 * 3_600,
            topProcesses: [
                ProcessUsage(name: "WebKit GPU", cpuPercent: 15.2),
                ProcessUsage(name: "WindowServer", cpuPercent: 14.0),
                ProcessUsage(name: "Xcode", cpuPercent: 8.4),
                ProcessUsage(name: "coreaudiod", cpuPercent: 6.1),
                ProcessUsage(name: "Finder", cpuPercent: 2.3),
                ProcessUsage(name: "Terminal", cpuPercent: 1.8),
                ProcessUsage(name: "Mail", cpuPercent: 1.2),
                ProcessUsage(name: "Musik", cpuPercent: 0.9),
            ]
        )
    }

    static func downloadHistory() -> [Double] {
        let pattern: [Double] = [
            280_000, 420_000, 360_000, 790_000, 580_000, 980_000,
            660_000, 1_240_000, 860_000, 940_000, 620_000, 1_120_000,
            900_000, 1_050_000, 1_100_000,
        ]
        var samples: [Double] = []
        samples.reserveCapacity(60)
        for index in 0..<60 {
            let base = pattern[index % pattern.count]
            let factor = 0.88 + Double((index * 7) % 5) * 0.06
            samples.append((base * factor).rounded())
        }
        return samples
    }

    static func plugSnapshot(now: Date = Date(), calendar: Calendar = Self.germanCalendar) -> PlugSnapshot {
        let today = calendar.startOfDay(for: now)
        func dayString(offset: Int) -> String {
            let date = calendar.date(byAdding: .day, value: offset, to: today) ?? today
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 12, c.day ?? 13)
        }

        // 30 Tage realistischer Verlauf je Steckdose.
        let deskProfile: [Double] = [2.6, 3.1, 2.2, 3.4, 2.5, 2.9, 1.9]
        let fridgeProfile: [Double] = [1.5, 1.6, 1.4, 1.7, 1.5, 1.6, 1.1]
        let tvProfile: [Double] = [0.6, 0.8, 0.5, 0.9, 0.7, 0.8, 0.4]

        func buildDays(_ profile: [Double]) -> [PlugReading.Day] {
            (-29...0).map { offset in
                let idx = (offset + 29) % profile.count
                let kwh = offset == 0 ? profile.last ?? 1.0 : profile[idx]
                return PlugReading.Day(day: dayString(offset: offset), kwh: kwh)
            }
        }

        let deskDays = buildDays(deskProfile)
        let fridgeDays = buildDays(fridgeProfile)
        let tvDays = buildDays(tvProfile)
        let sinceDay = "\(dayString(offset: -29))T08"

        return PlugSnapshot(
            updatedAt: now.timeIntervalSince1970,
            interval: 10,
            plugs: [
                PlugReading(
                    id: "demo-desk",
                    name: "Schreibtisch",
                    online: true,
                    on: true,
                    powerW: 188,
                    voltageV: 231,
                    currentA: 0.82,
                    todayKwh: 3.10,
                    yesterdayKwh: 3.40,
                    monthKwh: 68.5,
                    totalKwh: 142.0,
                    since: sinceDay,
                    days: deskDays,
                    error: nil
                ),
                PlugReading(
                    id: "demo-fridge",
                    name: "Kühlschrank",
                    online: true,
                    on: true,
                    powerW: 96,
                    voltageV: 231,
                    currentA: 0.42,
                    todayKwh: 1.45,
                    yesterdayKwh: 1.60,
                    monthKwh: 36.2,
                    totalKwh: 91.4,
                    since: sinceDay,
                    days: fridgeDays,
                    error: nil
                ),
                PlugReading(
                    id: "demo-tv",
                    name: "TV-Leiste",
                    online: true,
                    on: true,
                    powerW: 28,
                    voltageV: 231,
                    currentA: 0.13,
                    todayKwh: 0.71,
                    yesterdayKwh: 0.82,
                    monthKwh: 12.8,
                    totalKwh: 34.6,
                    since: sinceDay,
                    days: tvDays,
                    error: nil
                ),
            ],
            months: demoMonths(now: now, calendar: calendar)
        )
    }

    /// Vormonat und laufender Monat; die Summen passen zu `monthKwh` und `totalKwh` der Demo-Steckdosen.
    private static func demoMonths(now: Date, calendar: Calendar) -> [PlugMonth] {
        let keys = PlugMath.monthCosts([], now: now, calendar: calendar)
        func month(_ key: String, hours: Int, _ shares: [(String, Double)]) -> PlugMonth {
            PlugMonth(month: key, kwh: shares.reduce(0) { $0 + $1.1 }, since: "\(key)-01T00", days: (hours + 23) / 24,
                      hours: hours, possibleHours: hours,
                      plugs: shares.map { PlugMonth.Share(id: $0.0, kwh: $0.1) })
        }
        let elapsed = (calendar.component(.day, from: now) - 1) * 24 + calendar.component(.hour, from: now) + 1
        let previous = calendar.date(byAdding: .month, value: -1, to: now) ?? now
        let previousDays = calendar.range(of: .day, in: .month, for: previous)?.count ?? 30
        return [
            month(keys.previousKey, hours: previousDays * 24, [("demo-desk", 73.5), ("demo-fridge", 55.2), ("demo-tv", 21.8)]),
            month(keys.currentKey, hours: elapsed, [("demo-desk", 68.5), ("demo-fridge", 36.2), ("demo-tv", 12.8)]),
        ]
    }

    static func robotSnapshot(now: Date = Date()) -> RobotSnapshot {
        RobotSnapshot(
            updatedAt: now.timeIntervalSince1970,
            interval: 15,
            name: "Saugroboter",
            model: "demo.vacuum.s1",
            status: RobotStatus(
                state: "charging",
                battery: 100,
                cleanTime: 4080,
                cleanAreaM2: 64.0,
                error: nil,
                inCleaning: false,
                inReturning: false,
                dockState: "ok",
                washStatus: 0,
                dryStatus: 0,
                mode: "vac_and_mop",
                fan: "balanced",
                water: "medium",
                route: "standard"
            ),
            rooms: [
                RobotRoom(id: 16, name: "Wohnzimmer"),
                RobotRoom(id: 17, name: "Küche"),
                RobotRoom(id: 18, name: "Flur"),
                RobotRoom(id: 19, name: "Bad"),
                RobotRoom(id: 20, name: "Arbeitszimmer"),
                RobotRoom(id: 21, name: "Schlafzimmer"),
            ],
            options: RobotOptions(
                modes: ["vacuum", "vac_and_mop", "mop"],
                fan: ["quiet", "balanced", "turbo", "max"],
                water: ["low", "medium", "high"],
                route: ["fast", "standard", "deep"]
            ),
            consumables: [
                RobotConsumable(id: "filter_work_time", title: "Filter", used: 576_000, life: 540_000, unit: "s"),
                RobotConsumable(id: "main_brush_work_time", title: "Hauptbürste", used: 1_116_000, life: 1_080_000, unit: "s"),
                RobotConsumable(id: "side_brush_work_time", title: "Seitenbürste", used: 288_000, life: 720_000, unit: "s"),
                RobotConsumable(id: "strainer_work_times", title: "Sieb der Station", used: 62, life: 150, unit: "x"),
            ],
            summary: RobotSummary(count: 142, hours: 118, areaM2: 7_420, dustCollections: 129),
            records: [
                RobotRecord(begin: now.timeIntervalSince1970 - 18_000, duration: 4_080, areaM2: 64.0, complete: true, error: 0, type: "all"),
                RobotRecord(begin: now.timeIntervalSince1970 - 104_400, duration: 1_920, areaM2: 29.5, complete: true, error: 0, type: "segment"),
                RobotRecord(begin: now.timeIntervalSince1970 - 190_800, duration: 3_960, areaM2: 62.8, complete: true, error: 0, type: "all"),
                RobotRecord(begin: now.timeIntervalSince1970 - 277_200, duration: 1_380, areaM2: 19.2, complete: true, error: 0, type: "segment"),
            ],
            error: nil
        )
    }

    static func lightDevice() -> CloudDevice {
        let segmentParams: JSONValue = .object([
            "fields": .array([
                .object([
                    "fieldName": .string("segment"),
                    "elementRange": .object(["min": .int(0), "max": .int(11)]),
                ]),
            ]),
        ])
        let kelvinParams: JSONValue = .object([
            "range": .object(["min": .int(2200), "max": .int(6500)]),
        ])
        return CloudDevice(
            sku: "DEMO-L1",
            device: "00:00:00:00:00:01",
            deviceName: "Stehlampe",
            capabilities: [
                CloudCapability(type: "devices.capabilities.on_off", instance: "powerSwitch", parameters: nil),
                CloudCapability(type: "devices.capabilities.color_setting", instance: "colorTemperatureK", parameters: kelvinParams),
                CloudCapability(type: "devices.capabilities.dynamic_scene", instance: "lightScene", parameters: nil),
                CloudCapability(type: "devices.capabilities.segment_color_setting", instance: "segmentedColorRgb", parameters: segmentParams),
            ]
        )
    }

    static func lightScenes() -> [LightScene] {
        [
            LightScene(name: "Abend", value: .int(1)),
            LightScene(name: "Fokus", value: .int(2)),
            LightScene(name: "Kino", value: .int(3)),
            LightScene(name: "Aurora", value: .int(4)),
            LightScene(name: "Sonnenuntergang", value: .int(5)),
            LightScene(name: "Lesen", value: .int(6)),
        ]
    }

    static func lightFavorites() -> Set<String> {
        ["Abend", "Fokus", "Kino", "Aurora"]
    }

    static func lightPresets() -> [LightPreset] {
        [
            LightPreset(name: "Abend", kelvin: 2700, brightness: 45),
            LightPreset(name: "Fokus", kelvin: 4800, brightness: 90),
            LightPreset(name: "Kino", kelvin: 2400, brightness: 25),
            LightPreset(name: "Lesen", kelvin: 3600, brightness: 80),
        ]
    }

    static func usageSources(now: Date = Date()) -> [UsageStore.Source] {
        [
            UsageStore.Source(
                id: "Claude",
                usages: [
                    ProviderUsage(
                        name: "Claude",
                        meters: [
                            UsageMeter(title: "5 Std", usedFraction: 0.40, resetsAt: now.addingTimeInterval(2 * 3600 + 10 * 60)),
                            UsageMeter(title: "Woche", usedFraction: 0.22, resetsAt: now.addingTimeInterval(4 * 86_400)),
                        ],
                        updatedAt: now.addingTimeInterval(-120)
                    ),
                ],
                error: nil,
                fetchedAt: now
            ),
            UsageStore.Source(
                id: "Codex",
                usages: [
                    ProviderUsage(
                        name: "Codex",
                        meters: [
                            UsageMeter(title: "5 Std", usedFraction: 0.05, resetsAt: now.addingTimeInterval(4 * 3600 + 5 * 60)),
                            UsageMeter(title: "Woche", usedFraction: 0.12, resetsAt: now.addingTimeInterval(5 * 86_400)),
                        ],
                        detail: "Pro",
                        updatedAt: now.addingTimeInterval(-90)
                    ),
                ],
                error: nil,
                fetchedAt: now
            ),
            UsageStore.Source(
                id: "Copilot",
                usages: [
                    ProviderUsage(
                        name: "Copilot",
                        meters: [
                            UsageMeter(title: "Monat", usedFraction: 0.60, resetsAt: nil),
                        ],
                        detail: "120 von 300 übrig",
                        updatedAt: now.addingTimeInterval(-180)
                    ),
                ],
                error: nil,
                fetchedAt: now
            ),
            UsageStore.Source(
                id: "Antigravity",
                usages: [
                    ProviderUsage(
                        name: "Antigravity",
                        meters: [
                            UsageMeter(title: "Woche", usedFraction: 0.10, resetsAt: nil),
                        ],
                        updatedAt: now.addingTimeInterval(-180)
                    ),
                ],
                error: nil,
                fetchedAt: now
            ),
            UsageStore.Source(
                id: "Bonsai",
                usages: [
                    ProviderUsage(name: "Bonsai", meters: [],
                                  local: LocalModelStatus(availability: .ready, tokensPerSecond: 45, tokensToday: 12_400)),
                ],
                error: nil,
                fetchedAt: now
            ),
        ]
    }

    static func deckConfig() -> DeckConfig {
        DeckConfig(buttons: [
            // Apps aus /System/Applications für echte macOS-Icons ohne private Apps.
            DeckButton(title: "Safari", symbol: "safari.fill", color: "blue", action: .app("/System/Applications/Safari.app")),
            DeckButton(title: "Musik", symbol: "music.note", color: "pink", action: .app("/System/Applications/Music.app")),
            DeckButton(title: "Kalender", symbol: "calendar", color: "red", action: .app("/System/Applications/Calendar.app")),
            DeckButton(title: "Mail", symbol: "envelope.fill", color: "blue", action: .app("/System/Applications/Mail.app")),
            DeckButton(title: "Notizen", symbol: "note.text", color: "yellow", action: .app("/System/Applications/Notes.app")),
            DeckButton(title: "Terminal", symbol: "terminal.fill", color: "gray", action: .app("/System/Applications/Utilities/Terminal.app")),

            // Medien
            DeckButton(title: "Zurück", symbol: "backward.fill", color: "purple", action: .media("previous")),
            DeckButton(title: "Play/Pause", symbol: "playpause.fill", color: "green", action: .media("playpause")),
            DeckButton(title: "Weiter", symbol: "forward.fill", color: "purple", action: .media("next")),
            DeckButton(title: "Leiser", symbol: "speaker.wave.1.fill", color: "blue", action: .media("volumedown")),
            DeckButton(title: "Lauter", symbol: "speaker.wave.3.fill", color: "blue", action: .media("volumeup")),
            DeckButton(title: "Stumm", symbol: "speaker.slash.fill", color: "red", action: .media("mute")),

            // System
            DeckButton(title: "Mikro stumm", symbol: "mic.fill", color: "red", action: .system("micmute")),
            DeckButton(title: "Dunkelmodus", symbol: "circle.lefthalf.filled", color: "purple", action: .system("darkmode")),
            DeckButton(title: "Sperren", symbol: "lock.fill", color: "blue", action: .system("lock")),
            DeckButton(title: "Displays aus", symbol: "display", color: "gray", action: .system("displaysleep")),
            DeckButton(title: "Screenshot", symbol: "camera.viewfinder", color: "pink", action: .system("screenshot")),

            // Fokus
            DeckButton(title: "Pomodoro 25", symbol: "timer", color: "orange", group: "Fokus", action: .timer("25")),
            DeckButton(title: "Pause 5", symbol: "cup.and.saucer.fill", color: "teal", group: "Fokus", action: .timer("5")),

            // Licht
            DeckButton(title: "Licht an", symbol: "lightbulb.max.fill", color: "yellow", action: .govee("on", device: nil)),
            DeckButton(title: "Licht aus", symbol: "lightbulb.slash", color: "gray", action: .govee("off", device: nil)),
        ])
    }

    /// Befüllt alle Stores mit den Demodaten und schaltet Helfer sowie Netzwerk aus.
    @MainActor
    static func apply(
        agents: AgentStore,
        pullRequests: PullRequestStore? = nil,
        systemStats: SystemStatsProvider,
        plugs: PlugStore,
        robot: RobotStore,
        light: LightController,
        usage: UsageStore,
        study: StudyStore? = nil,
        deckStore: DeckConfigStore,
        liveState: DeckLiveState? = nil,
        now: Date = Date()
    ) {
        agents.applyDemo(sessions: agentSessions(now: now), now: now)
        pullRequests?.applyDemo(prs: Self.pullRequests(now: now), viewer: demoGitHubViewer, now: now)
        systemStats.applyDemo(snapshot: systemSnapshot(), downloadHistory: downloadHistory(), machineSubtitle: "MacBook Air")
        plugs.applyDemo(snapshot: plugSnapshot(now: now), pricePerKWh: defaultPricePerKWh)
        robot.applyDemo(snapshot: robotSnapshot(now: now))
        robot.plan.rooms = [16] // Ein Raum vorgewählt wie im Mockup.
        light.applyDemo(
            device: lightDevice(),
            isOn: true,
            brightness: 70,
            kelvin: 3200,
            color: RGBColor(packed: 0xFF9F0A),
            scenes: lightScenes(),
            favorites: lightFavorites(),
            presets: lightPresets(),
            segmentColors: RGBColor.gradient(from: RGBColor(packed: 0xFF9F0A), to: RGBColor(packed: 0x64D2FF), count: 12)
        )
        usage.applyDemo(sources: usageSources(now: now))
        let plan = studyPlan(now: now)
        study?.applyDemo(courses: studyCourses(now: now), plan: plan, entries: studyEntries(now: now, plan: plan), now: now)
        deckStore.applyDemo(config: deckConfig())
        liveState?.applyDemo()
    }

    // MARK: - Studium

    private static func studyTag(_ now: Date, _ days: Int) -> String {
        StudyMath.tag(Calendar.current.date(byAdding: .day, value: days, to: now) ?? now)
    }

    static func studyCourses(now: Date = Date()) -> [StudyCourse] {
        func exam(_ days: Int) -> String { studyTag(now, days) + "T09:00" }
        func topic(_ id: String, _ title: String, _ points: Double, _ count: Int) -> StudyTopic {
            StudyTopic(id: id, titel: title, punkte: points, fertig: count > 0, hinweis: count > 0 ? nil : "folgt",
                       typen: (0..<count).map { "\(id)/\($0)" })
        }
        return [
            StudyCourse(id: "stat", kurz: "Statistik", titel: "Statistik", klausur: exam(24), hinweis: nil, themen: [
                topic("lage", "Lagemaße", 20, 12), topic("vert", "Verteilungen", 30, 16),
                topic("test", "Hypothesentests", 30, 14), topic("regr", "Regression", 20, 0),
            ]),
            StudyCourse(id: "bwl", kurz: "BWL", titel: "Betriebswirtschaft", klausur: exam(31), hinweis: nil, themen: [
                topic("kost", "Kostenrechnung", 50, 10), topic("inv", "Investition", 50, 0),
            ]),
        ]
    }

    static func studyPlan(now: Date = Date()) -> [StudyDay] {
        let tasks: [(StudyDay.Kind, String)] = [
            (.block, "Lagemaße: Übungen 1–4"), (.block, "Verteilungen: Normalverteilung"), (.work, "Wiederholung, 15 min"),
            (.block, "Verteilungen: Binomialverteilung"), (.free, ""), (.block, "Hypothesentests: Grundlagen"),
            (.exam, "Probeklausur, 60 min"),
        ]
        return (-9...24).map { offset in
            let task = offset == 24 ? (.exam, "Statistik, 09:00") : tasks[(offset + 14) % tasks.count]
            return StudyDay(tag: studyTag(now, offset), art: task.0, text: task.1)
        }
    }

    static func studyEntries(now: Date = Date(), plan: [StudyDay]) -> [StudyEntry] {
        func entry(_ days: Double, _ key: String, _ right: Bool, _ cause: String? = nil) -> StudyEntry {
            StudyEntry(t: Int64((now.timeIntervalSince1970 - days * 86_400) * 1000), a: key, r: right ? 1 : 0, g: cause)
        }
        var result: [StudyEntry] = []
        for index in 0..<9 { for day in [9.0, 7, 1] { result.append(entry(day + Double(index) / 1000, "lage/\(index)", true)) } }
        for index in 0..<10 {
            result.append(entry(Double(index % 4) + 0.1 + Double(index) / 1000, "vert/\(index)", index % 4 != 3, index % 4 == 3 ? "f" : nil))
        }
        result += [entry(0.05, "test/0", true), entry(0.06, "test/1", false, "h"), entry(2, "kost/0", true)]
        result.append(StudyEntry(t: Int64((now.timeIntervalSince1970 - 2 * 86_400) * 1000), a: "probe/lage/k1", r: 1, p: 15, m: 20))
        // Alle vergangenen Lerntage bis auf den letzten sind abgehakt.
        let today = StudyMath.tag(now)
        for (index, day) in plan.filter({ $0.tag < today && $0.art != .free }).dropLast().enumerated() {
            result.append(entry(1 + Double(index) / 1000, "tag/\(day.tag)", true))
        }
        return StudyMath.merge([], result)
    }

    private static var germanCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "de_DE")
        return cal
    }
}

extension DemoData {
    static func localSites() -> ([LocalSite], [SiteListener]) {
        let live = SiteListener(pid: 42, name: "node", port: 52341, uid: 501, birth: 1,
                                directory: "/Demo/atelier", allowed: true)
        let atelier = LocalSite(id: "atelier", name: "Atelier", project: live.directory,
                                folder: "atelier", port: live.port)
        let catalog = LocalSite(id: "catalog", name: "Katalog", project: "/Demo/katalog",
                                folder: "katalog", port: 52342,
                                command: .init(executable: "npm", arguments: ["start"],
                                               environment: [:], directory: "/Demo/katalog"))
        return ([atelier, catalog], [live])
    }
}
