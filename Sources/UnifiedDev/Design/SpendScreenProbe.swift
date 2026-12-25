import AppKit
import Core
import SwiftUI

#if DEBUG
import Vision

@MainActor
enum SpendScreenProbe {
    private static let flag = "--spend-screen-probe"

    static var isRequested: Bool { CommandLine.arguments.contains(flag) }

    static func runAndExit() -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited)
        Task { await run() }
        RunLoop.main.run()
        exit(1)
    }

    private static var directory: String {
        ProbeHarness.text(flag, or: NSTemporaryDirectory() + "unifieddev-spend-screen")
    }

    private static func run() async {
        do {
            try FileManager.default.createDirectory(
                atPath: directory, withIntermediateDirectories: true
            )
        } catch {
            FileHandle.standardError.write(Data("\(directory): \(error)\n".utf8))
            exit(1)
        }
        let made: [(Scenario, Screen)]
        do {
            made = try await screens()
        } catch {
            FileHandle.standardError.write(Data("\(error)\n".utf8))
            exit(1)
        }
        var failures: [String] = []
        var said: [String: JSONValue] = [:]
        for (scenario, screen) in made {
            for scheme in [ColorScheme.light, .dark] {
                let name = "\(scenario.rawValue)-\(scheme)"
                guard let shot = await shoot(screen, scheme: scheme, named: name), let text = read(shot) else {
                    failures.append("\(name): nothing could be photographed and read")
                    continue
                }
                said[name] = .string(text)
                failures += SpendScreenReading.complaints(
                    about: text, expecting: scenario.sentence, naming: scenario.accounts
                ).map { "\(name): \($0)" }
            }
        }
        write(.object(["passed": .bool(failures.isEmpty), "failures": .strings(failures), "said": .object(said)]))
        exit(failures.isEmpty ? 0 : 1)
    }

    private static func write(_ report: JSONValue) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(report),
              (try? data.write(to: URL(filePath: directory + "/report.json"))) != nil else { exit(1) }
        FileHandle.standardError.write(data + Data("\n".utf8))
    }

    private static let bandHeight = 500
    private static let bandOverlap = 100
    private static let enlargement = 3

    private static func read(_ shot: NSBitmapImageRep) -> String? {
        guard let image = shot.cgImage else { return nil }
        var lines: [String] = []
        for top in stride(from: 0, to: image.height, by: bandHeight - bandOverlap) {
            guard let band = enlarged(image, from: top), let read = recognised(in: band) else { return nil }
            lines += read
        }
        return lines.joined(separator: "\n")
    }

    private static func enlarged(_ image: CGImage, from top: Int) -> CGImage? {
        let height = min(bandHeight, image.height - top)
        guard let band = image.cropping(to: CGRect(x: 0, y: top, width: image.width, height: height)),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: image.width * enlargement, height: height * enlargement,
                bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        context.interpolationQuality = .high
        context.draw(band, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
        return context.makeImage()
    }

    private static func recognised(in image: CGImage) -> [String]? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil else { return nil }
        return request.results?.compactMap { $0.topCandidates(1).first?.string }
    }

    private static let size = CGSize(width: 900, height: 1900)

    private typealias Screen = (board: SpendBoard, accounts: SpendAccountsState)

    private static func shoot(_ screen: Screen, scheme: ColorScheme, named name: String) async -> NSBitmapImageRep? {
        let host = NSHostingController(rootView: SpendScreenBody(
            board: screen.board, accounts: screen.accounts, span: .constant(.week)
        )
            .environment(\.colorScheme, scheme)
            .transaction { $0.disablesAnimations = true }
            .frame(width: size.width, height: size.height))
        host.sizingOptions = []
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.contentViewController = host
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(400))
        host.view.displayIfNeeded()
        guard let bitmap = host.view.bitmapImageRepForCachingDisplay(in: host.view.bounds),
              let context = NSGraphicsContext(bitmapImageRep: bitmap)
        else { return nil }
        if host.view.isFlipped {
            context.cgContext.translateBy(x: 0, y: size.height)
            context.cgContext.scaleBy(x: 1, y: -1)
        }
        host.view.layer?.render(in: context.cgContext)
        context.flushGraphics()
        guard let drawn = bitmap.representation(using: .png, properties: [:]) else { return nil }
        do {
            try drawn.write(to: URL(filePath: directory + "/" + name + ".png"))
            return bitmap
        } catch {
            FileHandle.standardError.write(Data("\(name): \(error)\n".utf8))
            return nil
        }
    }

    private static func screens() async throws -> [(Scenario, Screen)] {
        var made: [(Scenario, Screen)] = []
        for scenario in Scenario.allCases {
            let world = try SpendProbeWorld(at: directory + "/world-" + scenario.rawValue)
            try await scenario.populate(world)
            try await world.index()
            made.append((scenario, try await world.screen(scenario.daysRead)))
        }
        return made
    }

    private enum Scenario: String, CaseIterable {
        case noAccounts
        case empty
        case one
        case two
        case history
        case notRead
        case failed

        var daysRead: SpendProbeWorld.DaysRead {
            switch self {
            case .notRead: .never
            case .failed: .refused
            case .noAccounts, .empty, .one, .two, .history: .stored
            }
        }

        var sentence: String? {
            switch self {
            case .notRead: SpendLines.accountsNotRead
            case .failed: SpendLines.accountsFailed
            case .empty: SpendBoard.emptyLine
            case .noAccounts, .one, .two, .history: nil
            }
        }

        var accounts: [String] {
            switch self {
            case .empty, .notRead, .failed:
                []
            case .noAccounts:
                ["ada@home.example", "ada@codex.example"]
            case .one:
                ["ada@home.example", "ada@codex.example", "ada@client.example"]
            case .two:
                ["ada@home.example", "ada@codex.example", "ada@client.example", "Side project"]
            case .history:
                [
                    "ada@home.example", "ada@codex.example", "ada@client.example",
                    "Historic Claude Code spend", "Historic Codex spend",
                ]
            }
        }

        func populate(_ world: SpendProbeWorld) async throws {
            let claude = try world.defaultHome(.claudeCode)
            let codex = try world.defaultHome(.codex)
            try world.signIn(claude, as: "ada@home.example")
            try world.signIn(codex, as: "ada@codex.example")
            guard self != .empty else { return }
            try Self.week(in: claude, world: world)
            let today = Calendar.current.startOfDay(for: Date())
            try world.claude(250_000, in: claude, project: "lantern", on: today, as: "default-lantern")
            try world.codex(200_000, in: codex, project: "billing", on: today, as: "default-billing")
            switch self {
            case .noAccounts, .empty, .notRead, .failed:
                break
            case .one:
                let client = try await world.createAccount(.claudeCode, label: "Client")
                try world.signIn(client, as: "ada@client.example")
                try world.claude(900_000, in: client, project: "billing", on: today, as: "client-billing")
            case .two:
                let client = try await world.createAccount(.claudeCode, label: "Client")
                try world.signIn(client, as: "ada@client.example")
                try world.claude(900_000, in: client, project: "billing", on: today, as: "client-billing")
                let side = try await world.createAccount(.codex, label: "Side project")
                try world.codex(150_000, in: side, project: "lantern", on: today, as: "side-lantern")
            case .history:
                let first = try await world.createAccount(.claudeCode, label: "Client")
                try world.signIn(first, as: "ada@before.example")
                try world.claude(150_000, in: first, project: "billing", on: today, as: "before-billing")
                let oldCodex = try await world.createAccount(.codex, label: "Old codex")
                try world.codex(60_000, in: oldCodex, project: "billing", on: today, as: "old-codex")
                try await world.index()
                try await world.removeAccount(first)
                try await world.removeAccount(oldCodex)
                let client = try await world.createAccount(.claudeCode, label: "Client")
                try world.signIn(client, as: "ada@client.example")
                try world.claude(900_000, in: client, project: "billing", on: today, as: "client-billing")
            }
        }

        private static func week(in account: AgentAccountHome, world: SpendProbeWorld) throws {
            let today = Calendar.current.startOfDay(for: Date())
            let shape: [Int] = [2_000, 4_000, 10_000, 20_000, 60_000, 140_000, 600_000]
            for (offset, output) in shape.enumerated() {
                guard let day = Calendar.current.date(byAdding: .day, value: offset - 6, to: today) else { continue }
                try world.claude(
                    output, in: account, project: offset.isMultiple(of: 2) ? "billing" : "lantern",
                    on: day, as: "default-day-\(offset)"
                )
            }
        }
    }
}
#endif
