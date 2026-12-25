import AVFoundation
import Speech
import Core

@MainActor
@Observable
final class DictationRecorder {
    private(set) var isListening = false
    private(set) var failure: String?
    private(set) var transcript = ""
    private(set) var locale: Locale?

    @ObservationIgnored private let audioEngine = AVAudioEngine()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var recognitionTask: SFSpeechRecognitionTask?
    @ObservationIgnored private var finished: CheckedContinuation<Void, Never>?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var isStarting = false
    @ObservationIgnored private var recordingNumber = 0
    @ObservationIgnored private var phrases = DictationPhrases()

    var isIdle: Bool { !isListening && !isStarting && finished == nil }

    func start(hints: [String] = []) async {
        guard isIdle else { return }
        self.recordingNumber += 1
        let recordingNumber = self.recordingNumber
        isStarting = true
        defer { isStarting = false }
        failure = nil
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            failure = "Unified Dev needs microphone access. Allow it in System Settings, Privacy & Security, Microphone."
            return
        }
        guard await Self.speechAuthorised() else {
            failure = "Unified Dev needs speech recognition. Allow it in System Settings, Privacy & Security, Speech Recognition."
            return
        }
        guard recordingNumber == self.recordingNumber else { return }
        guard let recogniser = SFSpeechRecognizer(), recogniser.isAvailable else {
            failure = "Speech recognition is not available right now."
            return
        }
        guard recogniser.supportsOnDeviceRecognition else {
            failure = "On-device speech recognition is not available for \(recogniser.locale.identifier). Download the language in System Settings, Keyboard, Dictation."
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.requiresOnDeviceRecognition = true
        request.contextualStrings = hints

        let input = audioEngine.inputNode
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0), block: Self.feeding(request))
        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            input.removeTap(onBus: 0)
            failure = "The microphone could not start: \(error.localizedDescription)"
            return
        }

        transcript = ""
        locale = recogniser.locale
        phrases = DictationPhrases()
        self.request = request
        recognitionTask = recogniser.recognitionTask(with: request, resultHandler: Self.receiving(into: self, recordingNumber: recordingNumber))
        isListening = true
    }

    func stop() async -> String? {
        guard isListening else { return nil }
        let recordingNumber = self.recordingNumber
        isListening = false
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        await withCheckedContinuation { continuation in
            finished = continuation
            timeout = Task { [weak self] in
                guard (try? await Task.sleep(for: .seconds(3))) != nil else { return }
                self?.finish()
            }
        }
        guard recordingNumber == self.recordingNumber else { return nil }
        self.recordingNumber += 1
        recognitionTask?.cancel()
        recognitionTask = nil
        request = nil
        let heard = transcript
        transcript = ""
        return heard
    }

    func cancel() {
        recordingNumber += 1
        if isListening {
            isListening = false
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionTask?.cancel()
        recognitionTask = nil
        request = nil
        transcript = ""
        finish()
    }

    func dismissFailure() {
        failure = nil
    }

    private func heard(_ text: String, endsPhrase: Bool, isFinal: Bool) {
        phrases.hear(text, endsPhrase: endsPhrase, isFinal: isFinal)
        transcript = phrases.transcript
        if isFinal { finish() }
    }

    private func finish() {
        timeout?.cancel()
        timeout = nil
        finished?.resume()
        finished = nil
    }

    private nonisolated static func feeding(_ request: SFSpeechAudioBufferRecognitionRequest) -> AVAudioNodeTapBlock {
        { buffer, _ in request.append(buffer) }
    }

    private nonisolated static func receiving(
        into recorder: DictationRecorder, recordingNumber: Int
    ) -> @Sendable (SFSpeechRecognitionResult?, (any Error)?) -> Void {
        { [weak recorder] result, error in
            let text = result?.bestTranscription.formattedString
            let endsPhrase = result?.speechRecognitionMetadata != nil
            let isFinal = result?.isFinal ?? false || error != nil
            Task { @MainActor [recorder] in
                guard let recorder, recorder.recordingNumber == recordingNumber else { return }
                if let text {
                    recorder.heard(text, endsPhrase: endsPhrase, isFinal: isFinal)
                } else if isFinal {
                    recorder.finish()
                }
            }
        }
    }

    private nonisolated static func speechAuthorised() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }
}
