import Testing
@testable import Core

@Suite("Reading whether a review destination is in place")
struct ReviewDestinationReadingTests {
    private func reading(top: Double, bottom: Double? = nil, atEnd: Bool = false) -> ReviewDestinationReading {
        ReviewDestinationReading(
            top: top, bottom: bottom ?? top + 1, headerBottom: 36, viewportHeight: 600, isAtDocumentEnd: atEnd
        )
    }

    @Test("a file is in place only with its top just below the header", arguments: [
        (36.0, true), (35.0, true), (37.0, true), (34.0, false), (38.0, false), (-900.0, false), (4_000.0, false),
    ])
    func fileTop(top: Double, expected: Bool) {
        #expect(reading(top: top).isInPlace(.fileTop) == expected)
    }

    @Test("a file near the end is in place wherever the end of the review leaves it in view", arguments: [
        (36.0, true), (300.0, true), (599.0, true), (600.0, false), (4_000.0, false), (-20.0, false),
    ])
    func fileTopAtDocumentEnd(top: Double, expected: Bool) {
        #expect(reading(top: top, atEnd: true).isInPlace(.fileTop) == expected)
    }

    @Test("a line is in place only while its middle is in view below the header", arguments: [
        (300.0, 318.0, true), (18.0, 36.0, false), (28.0, 46.0, true),
        (590.0, 608.0, true), (600.0, 618.0, false), (4_000.0, 4_018.0, false),
    ])
    func line(top: Double, bottom: Double, expected: Bool) {
        #expect(reading(top: top, bottom: bottom).isInPlace(.line) == expected)
    }

    @Test("a block is in view as soon as any of it shows between the header and the foot", arguments: [
        (36.0, 90.0, true), (-500.0, 37.0, true), (-500.0, 36.0, false),
        (599.0, 900.0, true), (600.0, 900.0, false), (-500.0, 4_000.0, true),
    ])
    func inView(top: Double, bottom: Double, expected: Bool) {
        #expect(reading(top: top, bottom: bottom).isInView == expected)
    }

    @Test("scrolling by the distance to the centre puts the middle of a line at the middle of the viewport", arguments: [
        (688.0, 724.0), (-320.0, -284.0), (282.0, 318.0),
    ])
    func distanceToCentre(top: Double, bottom: Double) {
        let distance = reading(top: top, bottom: bottom).distance(to: .line)
        let centred = reading(top: top - distance, bottom: bottom - distance)
        #expect((centred.top + centred.bottom) / 2 == 300)
        #expect(centred.isInPlace(.line))
    }

    @Test("scrolling by the distance to the top of a file puts it just below the header", arguments: [917.0, -725.0, 36.0])
    func distanceToFileTop(top: Double) {
        let distance = reading(top: top).distance(to: .fileTop)
        #expect(reading(top: top - distance).isInPlace(.fileTop))
    }
}
