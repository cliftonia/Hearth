import Foundation
import os
import Speech

/// Why a recording could not be turned into words.
public enum RecordingTranscriptionError: Error, Sendable {
    /// Speech recognition has not been allowed, which can only be asked with the app in front.
    case notAllowed
    /// The phone has no speech recogniser for its language, or it cannot be used just now.
    case recognizerUnavailable
}

/// Turns recorded speech into text with the phone's own recogniser, as for a recording the watch sends.
public final class RecordingTranscriptionService: Sendable {
    /// What the recogniser reports for a recording with no words in it.
    private static let noSpeechCode = 1_110

    public init() {}

    /// The words in a recording; empty if it holds none.
    public func transcribe(_ audio: Data) async throws -> String {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            throw RecordingTranscriptionError.notAllowed
        }
        guard let recognizer = SFSpeechRecognizer(), recognizer.isAvailable else {
            throw RecordingTranscriptionError.recognizerUnavailable
        }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
        try audio.write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }
        let request = SFSpeechURLRecognitionRequest(url: fileURL)
        request.shouldReportPartialResults = false
        // Kept on the phone where it can be, so that what was said goes no further than the user's own devices.
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        let isAnswered = OSAllocatedUnfairLock(initialState: false)
        // Giving up the wait cancels the recognition, which then answers with an error.
        let recognition = OSAllocatedUnfairLock<SFSpeechRecognitionTask?>(uncheckedState: nil)
        return try await withTaskCancellationHandler {
            try await Self.words(of: request, by: recognizer, isAnswered: isAnswered, recognition: recognition)
        } onCancel: {
            recognition.withLockUnchecked { $0?.cancel() }
        }
    }

    private static func words(
        of request: SFSpeechURLRecognitionRequest,
        by recognizer: SFSpeechRecognizer,
        isAnswered: OSAllocatedUnfairLock<Bool>,
        recognition: OSAllocatedUnfairLock<SFSpeechRecognitionTask?>
    ) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let task = recognizer.recognitionTask(with: request) { result, error in
                guard result?.isFinal == true || error != nil else {
                    return
                }
                let isFirst = isAnswered.withLock { isAnswered in
                    defer { isAnswered = true }
                    return !isAnswered
                }
                guard isFirst else {
                    return
                }
                if let result {
                    continuation.resume(returning: result.bestTranscription.formattedString)
                } else if let error, (error as NSError).code != Self.noSpeechCode {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: "")
                }
            }
            recognition.withLockUnchecked { $0 = task }
            if Task.isCancelled {
                task.cancel()
            }
        }
    }
}
