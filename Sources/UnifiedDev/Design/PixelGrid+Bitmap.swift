import AppKit
import Core

#if DEBUG
extension PixelGrid {
    init(_ bitmap: NSBitmapImageRep) {
        let length = bitmap.bytesPerRow * bitmap.pixelsHigh
        self.init(
            bytes: bitmap.bitmapData.map { Array(UnsafeBufferPointer(start: $0, count: length)) } ?? [],
            width: bitmap.pixelsWide, height: bitmap.pixelsHigh,
            bytesPerRow: bitmap.bytesPerRow, bytesPerPixel: bitmap.bitsPerPixel / 8
        )
    }
}
#endif
