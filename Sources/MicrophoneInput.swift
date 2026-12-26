import AVFoundation

/// Captures the microphone and reports detected pitches on the main queue.
/// Call its methods from the main thread.
final class MicrophoneInput {
    enum Failure: LocalizedError {
        case noInput
        var errorDescription: String? { "No microphone found. Connect one and try again." }
    }

    var onPitch: ((Double?) -> Void)?
    /// Called when the system stopped capture (device change, phone call) and it should be restarted.
    var onNeedsRestart: (() -> Void)?

    private var engine: AVAudioEngine?
    private var observers: [NSObjectProtocol] = []

    /// Listens to the given input, or to the system default if it is nil or not connected.
    func start(inputID: String?) throws {
        stop()

        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        // Measurement mode turns off voice processing that would distort the signal.
        try session.setCategory(.record, mode: .measurement)
        try session.setPreferredInput(session.availableInputs?.first { $0.uid == inputID })
        try session.setActive(true)
        #endif

        let engine = AVAudioEngine()
        #if os(macOS)
        if let device = AudioInput.available().first(where: { $0.id == inputID })?.deviceID {
            try engine.inputNode.auAudioUnit.setDeviceID(device)
        }
        #endif
        // The hardware's own format; outputFormat can still describe the previous device.
        let format = engine.inputNode.inputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw Failure.noInput }

        var stream = PitchStream(sampleRate: format.sampleRate)
        engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            for pitch in stream.append(Self.mixToMono(buffer)) {
                DispatchQueue.main.async {
                    // Drop results from an engine that has since been stopped.
                    guard let self, self.engine === engine else { return }
                    self.onPitch?(pitch)
                }
            }
        }
        self.engine = engine
        observe(engine)
        do {
            try engine.start()
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func observe(_ engine: AVAudioEngine) {
        let center = NotificationCenter.default
        // Posted when, for example, headphones are plugged in; the engine stops itself.
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self, let engine = self.engine, !engine.isRunning else { return }
            self.onNeedsRestart?()
        })
        #if os(iOS)
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if type == AVAudioSession.InterruptionType.ended.rawValue { self?.onNeedsRestart?() }
        })
        #endif
    }

    private static func mixToMono(_ buffer: AVAudioPCMBuffer) -> [Float] {
        guard let channels = buffer.floatChannelData else { return [] }
        let count = Int(buffer.frameLength)
        // Summed, not averaged, so a guitar on one input of an audio interface stays at full level.
        var mono = [Float](repeating: 0, count: count)
        for channel in 0..<Int(buffer.format.channelCount) {
            for i in 0..<count { mono[i] += channels[channel][i * buffer.stride] }
        }
        return mono
    }
}
