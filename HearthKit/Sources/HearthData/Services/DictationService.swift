import AVFoundation
import Speech

/// What the recogniser has heard so far, and whether that is its last word.
public struct DictationUpdateDTO: Sendable, Equatable {
    public let text: String
    public let isFinal: Bool
}

/// Why listening could not begin.
public enum DictationError: Error, Sendable {
    /// The phone has no speech recogniser for its language, or it cannot be used just now.
    case recognizerUnavailable
    /// The microphone offers no audio to listen to.
    case microphoneUnavailable
}

/// Live speech-to-text from the microphone, using the phone's own recogniser.
@MainActor
public final class DictationService {
    /// Made at the first listen, once leave is given and the session records, then kept. On a Mac an engine whose
    /// microphone was looked at before then offers no audio at all, and throwing an engine away can stall on the
    /// system's audio server for long enough that the app is stopped, so one engine is made late and kept.
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var continuation: AsyncStream<DictationUpdateDTO>.Continuation?
    private var levelStream: AsyncStream<Double>?
    private var levelContinuation: AsyncStream<Double>.Continuation?
    private var routeObserver: (any NSObjectProtocol)?
    /// Made once and kept, as making one takes long enough to be felt at the start of every listen.
    private var recognizer: SFSpeechRecognizer?

    public init() {}

    /// Asks for leave to recognise speech and then to use the microphone; true only if both are given.
    public func requestAuthorization() async -> Bool {
        guard await Self.requestSpeechAuthorization() else {
            return false
        }
        return await AVAudioApplication.requestRecordPermission()
    }

    /// Makes the recogniser ahead of a listen that is likely, as a finger comes to rest on the composer, so that the
    /// listen itself begins sooner. It asks for nothing: without leave already given it does nothing, and it leaves
    /// the microphone and the audio session alone.
    public func prepare() {
        guard recognizer == nil, SFSpeechRecognizer.authorizationStatus() == .authorized else {
            return
        }
        recognizer = SFSpeechRecognizer()
    }

    /// Starts listening. The stream ends when recognition finishes or `stop()` is called.
    public func start() throws -> AsyncStream<DictationUpdateDTO> {
        stop()
        guard let recognizer = recognizer ?? SFSpeechRecognizer(), recognizer.isAvailable else {
            throw DictationError.recognizerUnavailable
        }
        self.recognizer = recognizer
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        let engine = self.engine ?? AVAudioEngine()
        self.engine = engine
        // After the microphone has changed, a reset makes the engine read the new one's format afresh.
        engine.reset()

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        // Keep speech on the phone wherever the recogniser can manage without Apple's servers.
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        // Only the latest level is kept: a listener that falls behind wants how loud it is now, not how loud it was.
        let (levelStream, levelContinuation) = AsyncStream.makeStream(of: Double.self, bufferingPolicy: .bufferingNewest(1))
        guard Self.installTap(on: engine.inputNode, feeding: request, levels: levelContinuation) else {
            throw DictationError.microphoneUnavailable
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            engine.inputNode.removeTap(onBus: 0)
            throw error
        }
        self.levelStream = levelStream
        self.levelContinuation = levelContinuation

        let (stream, continuation) = AsyncStream.makeStream(of: DictationUpdateDTO.self)
        self.request = request
        self.continuation = continuation
        self.task = Self.recognize(with: recognizer, request: request, continuation: continuation)
        observeRouteChanges()
        return stream
    }

    /// How loud the voice is, from 0 to 1, for as long as the listening now under way lasts.
    ///
    /// The stream ends when listening does, and is already over when nothing is listening. It has one reader.
    public func levels() -> AsyncStream<Double> {
        levelStream ?? AsyncStream { $0.finish() }
    }

    /// Stops listening and ends the streams. Harmless when nothing is running.
    public func stop() {
        if let routeObserver {
            NotificationCenter.default.removeObserver(routeObserver)
        }
        routeObserver = nil
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.cancel()
        continuation?.finish()
        levelContinuation?.finish()
        request = nil
        task = nil
        continuation = nil
        levelStream = nil
        levelContinuation = nil
    }

    /// Watches for the microphone changing under the engine, as when headphones are put in or taken out.
    private func observeRouteChanges() {
        routeObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.resumeAfterRouteChange() }
        }
    }

    /// The engine stops itself when the microphone changes. Listening carries on with the new one, feeding the same
    /// recognition, so what was already said is kept. If the new microphone cannot be used, listening ends.
    private func resumeAfterRouteChange() {
        guard let engine, let request, let levelContinuation else {
            return
        }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        engine.reset()
        guard Self.installTap(on: engine.inputNode, feeding: request, levels: levelContinuation) else {
            stop()
            return
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            stop()
        }
    }
}

// The callbacks below arrive on audio and recogniser queues, so they are built outside the main actor.
private extension DictationService {
    nonisolated static func requestSpeechAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    /// Feeds the microphone's audio to the recogniser, and reports how loud each piece of it is.
    /// False when the microphone has no usable format, or when the engine still holds the format of a microphone that
    /// has gone: installing a tap then raises an Objective-C exception, which Swift cannot catch and which ends the app.
    nonisolated static func installTap(
        on node: AVAudioInputNode,
        feeding request: SFSpeechAudioBufferRecognitionRequest,
        levels: AsyncStream<Double>.Continuation
    ) -> Bool {
        let format = node.outputFormat(forBus: 0)
        let hardware = node.inputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0, format.sampleRate == hardware.sampleRate else {
            return false
        }
        node.removeTap(onBus: 0)
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
            levels.yield(level(of: buffer))
        }
        return true
    }

    /// How loud the buffer's first channel is, from 0 to 1. Audio that is not floating point counts as silence.
    nonisolated static func level(of buffer: AVAudioPCMBuffer) -> Double {
        guard let channel = buffer.floatChannelData?[0] else {
            return 0
        }
        return VoiceLevelMeter.level(of: UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }

    /// Passes on each transcription as it firms up, and ends the stream on the last one or on a failure.
    nonisolated static func recognize(
        with recognizer: SFSpeechRecognizer,
        request: SFSpeechAudioBufferRecognitionRequest,
        continuation: AsyncStream<DictationUpdateDTO>.Continuation
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            if let result {
                continuation.yield(DictationUpdateDTO(text: result.bestTranscription.formattedString, isFinal: result.isFinal))
            }
            if error != nil || result?.isFinal == true {
                continuation.finish()
            }
        }
    }
}
