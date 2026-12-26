import AVFoundation
import Observation

enum TunerMode: String, CaseIterable, Identifiable {
    case chromatic = "Any Pitch"
    case standard = "Standard"
    case alternate = "Alternate"
    var id: Self { self }
}

@MainActor
@Observable
final class TunerModel {
    /// Within this many cents counts as in tune.
    nonisolated static let inTuneCents = 5.0

    enum Status: Equatable {
        case idle, listening, denied
        case failed(String)
    }

    /// What the tuner makes of the current sound.
    struct Reading: Equatable {
        /// The note being compared against: the nearest semitone, or the matched string.
        let note: Note
        let cents: Double
        let frequency: Double
        /// In the string modes, whether the sound is close enough to be one of the six strings.
        var isMatch = true

        var isInTune: Bool { isMatch && abs(cents) <= TunerModel.inTuneCents }
    }

    var mode: TunerMode {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: "mode")
            clear()
        }
    }
    var alternate: Tuning {
        didSet {
            UserDefaults.standard.set(alternate.id, forKey: "alternate")
            clear()
        }
    }

    /// The chosen input's id, or nil for the system default. Kept while the input is unplugged,
    /// so it is used again when it comes back.
    var inputID: String? {
        didSet {
            guard inputID != oldValue else { return }
            UserDefaults.standard.set(inputID, forKey: "input")
            reopenMicrophone()
        }
    }
    private(set) var inputs: [AudioInput] = []
    /// The chosen input if it is connected, otherwise nil: what is really in use.
    var connectedInputID: String? { inputs.first { $0.id == inputID }?.id }

    private(set) var status = Status.idle
    private(set) var reading: Reading?
    /// False once the sound has stopped and `reading` is only lingering on screen.
    private(set) var isSounding = false
    private(set) var activeString: Int?
    /// The latest offset in cents for each string played so far.
    private(set) var stringCents: [Int: Double] = [:]

    /// The strings to tune to, or nil when detecting any pitch.
    var tuning: Tuning? {
        switch mode {
        case .chromatic: nil
        case .standard: .standard
        case .alternate: alternate
        }
    }

    @ObservationIgnored private let microphone = MicrophoneInput()
    @ObservationIgnored private var stabilizer = PitchStabilizer()
    @ObservationIgnored private var lastHeard = Date.distantPast
    @ObservationIgnored private var wantsToListen = false

    init() {
        let defaults = UserDefaults.standard
        mode = defaults.string(forKey: "mode").flatMap(TunerMode.init) ?? .chromatic
        let saved = defaults.string(forKey: "alternate")
        alternate = Tuning.alternates.first { $0.id == saved } ?? Tuning.alternates[0]
        inputID = defaults.string(forKey: "input")
        inputs = AudioInput.available()
        for name in AudioInput.changeNotifications {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.inputsChanged() }
            }
        }
        microphone.onPitch = { [weak self] frequency in
            MainActor.assumeIsolated { self?.receive(frequency) }
        }
        microphone.onNeedsRestart = { [weak self] in
            MainActor.assumeIsolated { self?.reopenMicrophone() }
        }
    }

    func start() async {
        wantsToListen = true
        guard status != .listening else { return }
        let allowed = await AVCaptureDevice.requestAccess(for: .audio)
        guard wantsToListen, status != .listening else { return }
        guard allowed else {
            status = .denied
            return
        }
        openMicrophone()
    }

    func stop() {
        wantsToListen = false
        microphone.stop()
        clear()
        if status == .listening { status = .idle }
    }

    private func inputsChanged() {
        let previous = connectedInputID
        inputs = AudioInput.available()
        // Switch when the chosen input comes or goes, or when any input appears after a failure.
        if connectedInputID != previous || status != .listening { reopenMicrophone() }
    }

    /// Restarts capture, unless it was never allowed or the app is not meant to be listening.
    private func reopenMicrophone() {
        guard wantsToListen else { return }
        switch status {
        case .listening, .failed: openMicrophone()
        case .idle, .denied: break
        }
    }

    private func openMicrophone() {
        clear()
        do {
            try microphone.start(inputID: inputID)
            inputs = AudioInput.available()
            status = .listening
        } catch {
            microphone.stop()
            status = .failed(error.localizedDescription)
        }
    }

    private func clear() {
        reading = nil
        isSounding = false
        activeString = nil
        stringCents = [:]
        stabilizer = PitchStabilizer()
    }

    /// Handles one detector result: a frequency in Hz, or nil for no clear pitch.
    func receive(_ frequency: Double?, at time: Date = .now) {
        guard let midi = stabilizer.add(frequency.map(Pitch.midi)) else {
            // Leave the last reading up briefly so it can be read after the note fades.
            let silence = time.timeIntervalSince(lastHeard)
            if silence > 0.3 {
                isSounding = false
                activeString = nil
            }
            if silence > 2 { reading = nil }
            return
        }
        lastHeard = time
        isSounding = true
        let steadied = Pitch.frequency(fromMidi: midi)

        guard let tuning else {
            let nearest = Int(midi.rounded())
            reading = Reading(note: Note(midi: nearest), cents: (midi - Double(nearest)) * 100, frequency: steadied)
            return
        }
        let match = tuning.closestString(toMidi: midi)
        reading = Reading(note: tuning.strings[match.stringIndex], cents: match.cents,
                          frequency: steadied, isMatch: match.isWithinWindow)
        activeString = match.isWithinWindow ? match.stringIndex : nil
        if let activeString { stringCents[activeString] = match.cents }
    }
}
