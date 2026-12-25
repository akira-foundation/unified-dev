#if DEBUG
import Core
import CoreGraphics
import Vision

@MainActor
enum ProbeText {
    private static let bandHeight = 500
    private static let bandOverlap = 100
    private static let enlargement = 3

    static func read(_ image: CGImage, downTo bottom: Int = .max) -> String? {
        let bottom = min(bottom, image.height)
        var lines: [String] = []
        for top in stride(from: 0, to: bottom, by: bandHeight - bandOverlap) {
            let area = CGRect(x: 0, y: top, width: image.width, height: min(bandHeight, bottom - top))
            guard let band = image.cropping(to: area) else { return nil }
            if InkReading.of(band).ink == 0 { continue }
            guard let large = enlarged(band), let read = recognised(in: large) else { return nil }
            lines += read
        }
        return lines.joined(separator: "\n")
    }

    private static func enlarged(_ image: CGImage) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: image.width * enlargement, height: image.height * enlargement,
                bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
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
