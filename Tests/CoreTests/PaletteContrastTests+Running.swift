import Testing
@testable import Core

extension PaletteContrastTests {
    @Test("running is the accent the owner picked, whichever that is", arguments: everyAccent)
    func runningIsTheAccent(swatch: Swatch) {
        for isDark in [false, true] {
            let accent = swatch.ink(dark: isDark)
            #expect(accent.running == accent.ink)
            #expect(
                Contrast.ratio(accent.running, PaletteInk.surface.member(dark: isDark)) >= Contrast.nonTextFloor,
                "running on \(swatch.name), \(isDark ? "dark" : "light")"
            )
        }
    }

    @Test("running cannot be mistaken for a dim mark, on Graphite least of all", arguments: everyAccent)
    func runningIsNotTheQuietInk(swatch: Swatch) {
        for isDark in [false, true] {
            let quiet = PaletteInk.textTertiary.member(dark: isDark)
            let measured = Contrast.deltaE(swatch.ink(dark: isDark).running, quiet)
            #expect(measured >= 20, "\(swatch.name), \(isDark ? "dark" : "light"): \(measured)")
        }
    }

    @Test("news reads apart from running, whatever the accent", arguments: everyAccent)
    func newsIsNotRunning(swatch: Swatch) {
        for isDark in [false, true] {
            let accent = swatch.ink(dark: isDark)
            let news = PaletteInk.news.member(dark: isDark)
            for (name, colour) in [("ink", accent.running), ("fill", accent.fill)] {
                let measured = Contrast.deltaE(news, colour)
                #expect(
                    measured >= AccentInk.collisionDistance,
                    "news against the \(swatch.name) \(name), \(isDark ? "dark" : "light"): \(measured)"
                )
            }
        }
    }

    @Test("running keeps the owner's accent even where that comes close to another meaning", arguments: everyAccent)
    func whereRunningComesClose(swatch: Swatch) {
        let expected: [Bool: [String: [PaletteMeaning]]] = [
            false: ["red": [.negative]],
            true: ["red": [.negative], "orange": [.warning], "green": [.positive]],
        ]
        for isDark in [false, true] {
            let running = swatch.ink(dark: isDark).running
            let close = PaletteMeaning.allCases.filter {
                Contrast.deltaE(running, $0.ink.member(dark: isDark)) < AccentInk.collisionDistance
            }
            #expect(close == expected[isDark]?[swatch.name, default: []], "\(swatch.name), \(isDark ? "dark" : "light")")
        }
    }

    @Test("news reads apart from every other meaning and from the quiet ink")
    func newsIsNoOtherMeaning() {
        let others = PaletteMeaning.allCases.filter { $0 != .news }.map { ("\($0)", $0.ink) }
            + [("textTertiary", PaletteInk.textTertiary)]
        for isDark in [false, true] {
            let news = PaletteInk.news.member(dark: isDark)
            for (name, ink) in others {
                let measured = Contrast.deltaE(news, ink.member(dark: isDark))
                #expect(
                    measured >= AccentInk.collisionDistance,
                    "news against \(name), \(isDark ? "dark" : "light"): \(measured)"
                )
            }
        }
    }
}

@Suite("Which ink a workspace's status is drawn in")
struct WorkspaceStatusInkTests {
    @Test("running alone takes the accent, and unread and an open pull request take the news hue")
    func whoTakesTheAccent() {
        #expect(WorkspaceStatus.allCases.filter { WorkspaceStatusInk($0) == .running } == [.running])
        #expect(WorkspaceStatus.allCases.filter { WorkspaceStatusInk($0) == .meaning(.news) } == [.unread, .pullRequestOpen])
    }

    @Test("every other status keeps the colour it had")
    func theRestIsUnchanged() {
        let expected: [WorkspaceStatus: WorkspaceStatusInk] = [
            .settingUp: .tertiary, .awaitingPermission: .meaning(.negative), .setupFailed: .meaning(.warning),
            .merged: .meaning(.merged), .closed: .tertiary, .conflicted: .meaning(.negative),
            .checksFailing: .meaning(.negative), .checksRunning: .meaning(.warning),
            .checksPassed: .meaning(.positive), .draft: .tertiary, .changed: .secondary, .clean: .tertiary,
        ]
        for (status, ink) in expected {
            #expect(WorkspaceStatusInk(status) == ink, "\(status)")
        }
    }
}
