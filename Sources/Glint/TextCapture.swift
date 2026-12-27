import CoreGraphics
import Vision
import GlintCore

enum TextCapture {
    // 非 MainActor 的 async 方法在通用执行器上运行，Vision 的同步识别不占用主线程。
    static func recognize(_ image: CGImage, language: CapturePreferences.Language) async throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = language.identifiers

        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } onCancel: {
            request.cancel()
        }
        try Task.checkCancellation()

        let fragments = (request.results ?? []).compactMap { observation -> TextLayout.Fragment? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return (candidate.string, observation.boundingBox)
        }
        return TextLayout.readingOrder(fragments)
    }
}
