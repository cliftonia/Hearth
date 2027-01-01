import Foundation
import HearthWatchLink

// MARK: - Actions

extension WatchPresenter {
    /// Begins a conversation of its own.
    func newSessionAction() async {
        await open(.startSession)
    }

    /// Carries on an earlier conversation.
    func resumeAction(_ session: WatchSession) async {
        await open(.resumeSession(id: session.id))
    }

    /// Stops listening and speaking until tapped again; from a failure, tries again.
    func muteAction() async {
        switch viewModel.state {
        case .muted, .unavailable:
            // A failure may be on screen with its loop still alive, waiting to listen again.
            await startLoop()
        case .listening, .thinking, .speaking:
            await halt()
            viewModel.state = .muted
            viewModel.caption = ""
        case .connecting:
            break
        }
    }

    /// Cuts a reply short and goes back to listening.
    func interruptAction() async {
        guard viewModel.state == .thinking || viewModel.state == .speaking else {
            return
        }
        await startLoop()
    }

    /// Stops everything, goes back to the first screen, and fetches the list the conversation has changed.
    func endAction() async {
        await halt()
        viewModel.path = []
        await refreshAction()
    }
}

// MARK: - The conversation loop

extension WatchPresenter {
    /// How long the phone may stay silent in the middle of a turn before it is given up on. A model that has to be
    /// loaded first can take the better part of this.
    private static let patienceInterval: Duration = .seconds(90)
    /// How long a failure stays on screen before listening starts again.
    private static let failurePause: Duration = .seconds(2)

    /// Shows the conversation screen, asks the phone to open the conversation, and starts listening.
    private func open(_ request: WatchRequest) async {
        viewModel.state = .connecting
        viewModel.caption = ""
        viewModel.path = [.voice]
        guard await dependencies.recorder.requestPermission() else {
            fail(WatchStrings.microphoneDenied)
            return
        }
        do {
            try await dependencies.link.send(request)
        } catch {
            logger.error("The conversation could not be opened: \(error.localizedDescription, privacy: .public)")
            fail(WatchStrings.cannotReachPhone)
            return
        }
        await startLoop()
    }

    /// Starts listening, once any loop already running has wound up, so that there is never more than one. Nothing
    /// is started if the conversation screen was left in the meantime.
    private func startLoop() async {
        await halt()
        guard viewModel.path == [.voice] else {
            return
        }
        loopTask = Task { await self.loop() }
    }

    /// Stops listening, speaking and any reply on its way, and waits for the loop to wind up.
    ///
    /// A loop started while this one was being waited for is stopped as well, so that none is left running unheld.
    private func halt() async {
        repeat {
            let running = loopTask
            running?.cancel()
            dependencies.speaker.stop()
            if turn != nil {
                endTurn(failure: nil)
                try? await dependencies.link.send(.stop)
            }
            await running?.value
            if loopTask == running {
                loopTask = nil
            }
        } while loopTask != nil
    }

    /// Ends the loop with the reason shown where the caption would be.
    private func fail(_ message: String) {
        viewModel.state = .unavailable
        viewModel.caption = message
    }

    private func loop() async {
        while !Task.isCancelled {
            viewModel.state = .listening
            viewModel.caption = ""
            do {
                let audio = try await dependencies.recorder.record { [viewModel] in viewModel.level = $0 }
                guard let audio else {
                    continue
                }
                guard await respond(to: audio) else {
                    return
                }
            } catch is CancellationError {
                return
            } catch {
                logger.error("Recording failed: \(error.localizedDescription, privacy: .public)")
                fail(WatchStrings.cannotRecord)
                return
            }
        }
    }

    /// Sends the recording to the phone and speaks the reply sentence by sentence as it arrives.
    ///
    /// - Returns: Whether to go on listening.
    private func respond(to audio: Data) async -> Bool {
        viewModel.state = .thinking
        let (sentences, continuation) = AsyncStream.makeStream(of: Spoken.self)
        let turnID = dependencies.makeTurnID()
        turn = Turn(id: turnID, sentences: continuation)
        renewPatience()
        do {
            try await dependencies.link.send(.say(turnID: turnID, audio: audio))
        } catch {
            logger.error("The recording did not reach the phone: \(error.localizedDescription, privacy: .public)")
            endTurn(failure: nil)
            fail(WatchStrings.cannotReachPhone)
            return false
        }
        for await sentence in sentences {
            guard !Task.isCancelled else {
                return false
            }
            viewModel.state = .speaking
            viewModel.caption = sentence.text
            await speak(sentence)
        }
        guard !Task.isCancelled else {
            return false
        }
        return await settle(failure: lastFailure)
    }

    /// Plays the phone's voice where it sent one, and falls back to a voice of the watch's own.
    private func speak(_ sentence: Spoken) async {
        let speed = viewModel.speed.rate
        if let audio = sentence.audio, await dependencies.speaker.play(audio, speed) {
            return
        }
        guard !Task.isCancelled else {
            return
        }
        await dependencies.speaker.speak(sentence.text, viewModel.voiceID, speed)
    }

    /// Shows why a turn failed, for a moment, before listening again.
    private func settle(failure: WatchFailureKind?) async -> Bool {
        lastFailure = nil
        let message: String
        switch failure {
        case nil, .nothingHeard:
            return true
        case .cannotListen:
            fail(WatchStrings.cannotListen)
            return false
        case .cannotAnswer:
            message = WatchStrings.cannotAnswer
        case .sessionMissing:
            message = WatchStrings.sessionMissing
        }
        viewModel.state = .unavailable
        viewModel.caption = message
        try? await Task.sleep(for: Self.failurePause)
        return !Task.isCancelled
    }

    /// Gives the phone a fresh allowance of silence.
    func renewPatience() {
        patience?.cancel()
        patience = Task { [weak self] in
            try? await Task.sleep(for: Self.patienceInterval)
            guard !Task.isCancelled, let self, self.turn != nil else {
                return
            }
            self.logger.error("The phone went quiet in the middle of a turn")
            self.endTurn(failure: .cannotAnswer)
        }
    }

    /// Closes the turn, which lets the loop finish speaking what has arrived and move on.
    func endTurn(failure: WatchFailureKind?) {
        patience?.cancel()
        patience = nil
        lastFailure = failure
        turn?.sentences.finish()
        turn = nil
    }
}
