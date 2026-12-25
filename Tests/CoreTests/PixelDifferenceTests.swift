import Testing
@testable import Core

@Suite("Pixel difference")
struct PixelDifferenceTests {
    private func grid(_ pixels: [[UInt8]], width: Int = 2, padding: Int = 0) -> PixelGrid {
        let bytesPerPixel = pixels.first?.count ?? 4
        let bytesPerRow = width * bytesPerPixel + padding
        var bytes: [UInt8] = []
        for start in stride(from: 0, to: pixels.count, by: width) {
            bytes += pixels[start..<start + width].flatMap(\.self)
            bytes += Array(repeating: 0xAB, count: padding)
        }
        return PixelGrid(
            bytes: bytes, width: width, height: pixels.count / width,
            bytesPerRow: bytesPerRow, bytesPerPixel: bytesPerPixel
        )
    }

    private let white: [UInt8] = [255, 255, 255, 255]
    private let black: [UInt8] = [0, 0, 0, 255]

    @Test func identicalGridsDifferNowhere() {
        let picture = grid([white, black, black, white])

        #expect(PixelDifference.share(picture, picture) == 0)
        #expect(PixelDifference.isSame(picture, picture))
    }

    @Test func theShareCountsPixelsNotChannels() {
        let before = grid([white, white, white, white])
        let after = grid([black, white, white, white])

        #expect(PixelDifference.share(before, after) == 0.25)
        #expect(!PixelDifference.isSame(before, after))
    }

    @Test func aDifferenceWithinTheToleranceIsNotCounted() {
        let before = grid([[100, 100, 100, 255], white])
        let within = grid([[108, 92, 100, 255], white])
        let beyond = grid([[109, 100, 100, 255], white])

        #expect(PixelDifference.share(before, within) == 0)
        #expect(PixelDifference.share(before, beyond) == 0.5)
    }

    @Test func rowPaddingIsNeverCompared() {
        let padded = grid([white, black, black, white], padding: 4)
        let other = PixelGrid(
            bytes: padded.bytes.enumerated().map { $0.offset % 12 >= 8 ? 0x00 : $0.element },
            width: padded.width, height: padded.height,
            bytesPerRow: padded.bytesPerRow, bytesPerPixel: padded.bytesPerPixel
        )

        #expect(PixelDifference.share(padded, other) == 0)
    }

    @Test func rowsAreComparedInPlaceWhenTheStridesDiffer() {
        let tight = grid([white, white, black, black, white, white])
        let padded = grid([white, white, black, white, white, white], padding: 4)

        #expect(PixelDifference.share(tight, padded) == 1.0 / 6)
        #expect(PixelDifference.share(padded, tight) == 1.0 / 6)
        #expect(PixelDifference.share(tight, grid([white, white, black, black, white, white], padding: 4)) == 0)
    }

    @Test func gridsOfDifferentSizesCannotBeCompared() {
        let narrow = grid([white, white], width: 1)
        let wide = grid([white, white], width: 2)

        #expect(PixelDifference.share(narrow, wide) == nil)
        #expect(!PixelDifference.isSame(narrow, wide))
    }

    @Test func aGridShorterThanItClaimsCannotBeCompared() {
        let whole = grid([white, white, white, white])
        let cut = PixelGrid(
            bytes: Array(whole.bytes.prefix(8)), width: 2, height: 2, bytesPerRow: 8, bytesPerPixel: 4
        )

        #expect(PixelDifference.share(whole, cut) == nil)
    }

    @Test func gridsWithNoBytesPerPixelCannotBeCompared() {
        let empty = PixelGrid(bytes: [1, 2, 3, 4], width: 2, height: 2, bytesPerRow: 0, bytesPerPixel: 0)

        #expect(PixelDifference.share(empty, empty) == nil)
        #expect(!PixelDifference.isSame(empty, empty))
    }
}
