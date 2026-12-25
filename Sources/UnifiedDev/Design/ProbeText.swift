#if DEBUG
import CoreGraphics
import Vision

@MainActor
enum ProbeText {
    private static let bandHeight = 500
    private static let bandOverlap = 100
    private static let enlargement = 3

    static func read(_ image: CGImage) -> String? {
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
}
#endif
