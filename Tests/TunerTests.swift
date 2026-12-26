import AVFoundation
import SwiftUI
import XCTest

final class TunerTests: XCTestCase {
    /// A plucked-string-like tone: decaying harmonics, slightly stretched, with a weak fundamental
    /// (as phone and laptop microphones hear low strings), plus white noise.
    private func pluck(_ frequency: Double, rate: Double, seconds: Double = 1, fundamental: Double = 0.3,
                       level: Double = 0.1, noise: Double = 0.02) -> [Float] {
        var generator = SystemRandomNumberGenerator()
        let harmonics = (1...10).filter { Double($0) * frequency < rate / 2 }
        return (0..<Int(rate * seconds)).map { i in
            let t = Double(i) / rate
            var sample = 0.0
            for n in harmonics {
                let k = Double(n)
                let stretched = k * frequency * (1 + 0.00005 * k * k).squareRoot()
                let amplitude = (n == 1 ? fundamental : 1 / k) * exp(-t * (0.8 + 0.3 * k))
                sample += amplitude * sin(2 * .pi * stretched * t + k)
            }
            return Float(level * (sample + Double.random(in: -noise...noise, using: &generator)))
        }
    }

    func testEveryStringOfEveryTuningIsAccurate() {
        var worst = 0.0
        let strings = ([Tuning.standard] + Tuning.alternates).flatMap(\.strings)
        let distinct = Dictionary(strings.map { ($0.midi, $0) }, uniquingKeysWith: { first, _ in first }).values
        for rate in [44100.0, 48000, 96000] {
            for note in distinct {
                for offset in [-40.0, 0, 13] {
                    let target = Double(note.midi) + offset / 100
                    var stream = PitchStream(sampleRate: rate)
                    let results = stream.append(pluck(Pitch.frequency(fromMidi: target), rate: rate))
                    let pitches = results.compactMap { $0 }.map(Pitch.midi)
                    XCTAssertGreaterThan(Double(pitches.count), Double(results.count) * 0.9, "\(note.fullName) @\(rate)")
                    for pitch in pitches {
                        let error = abs(pitch - target) * 100
                        worst = max(worst, error)
                        XCTAssertLessThan(error, 3, "\(note.fullName) \(offset) @\(rate)")
                    }
                }
            }
        }
        print("WORST ERROR (cents):", worst)
    }

    func testHighFretsAndQuietNotes() {
        for (frequency, level) in [(659.26, 0.1), (1318.5, 0.1), (110.0, 0.005)] {
            var stream = PitchStream(sampleRate: 48000)
            let pitches = stream.append(pluck(frequency, rate: 48000, seconds: 0.5, level: level)).compactMap { $0 }
            XCTAssertFalse(pitches.isEmpty)
            for pitch in pitches { XCTAssertEqual(1200 * log2(pitch / frequency), 0, accuracy: 4) }
        }
    }

    func testNoiseAndSilenceHaveNoPitch() {
        var stream = PitchStream(sampleRate: 48000)
        let noise = (0..<96000).map { _ in Float.random(in: -0.3...0.3) }
        XCTAssertTrue(stream.append(noise).allSatisfy { $0 == nil })
        XCTAssertTrue(stream.append([Float](repeating: 0.1, count: 96000)).suffix(20).allSatisfy { $0 == nil })
    }

    func testTuningsParse() {
        for tuning in [Tuning.standard] + Tuning.alternates {
            XCTAssertEqual(tuning.strings.count, 6, tuning.name)
            XCTAssertEqual(tuning.strings.map(\.midi), tuning.strings.map(\.midi).sorted(), tuning.name)
        }
        XCTAssertEqual(Tuning.standard.strings.map(\.midi), [40, 45, 50, 55, 59, 64])
        XCTAssertEqual(Note("Eb2")?.midi, 39)
        XCTAssertEqual(Note(midi: 69).fullName, "A4")
    }

    @MainActor private func play(_ frequency: Double, into model: TunerModel) {
        var stream = PitchStream(sampleRate: 48000)
        for pitch in stream.append(pluck(frequency, rate: 48000)) { model.receive(pitch) }
    }

    @MainActor func testStringModeMatchesAndRejects() {
        let model = TunerModel()
        model.mode = .standard
        play(108.5, into: model)
        XCTAssertEqual(model.activeString, 1)
        XCTAssertEqual(model.stringCents[1]!, -23.8, accuracy: 2)
        play(196, into: model)
        XCTAssertEqual(model.activeString, 3)
        XCTAssertTrue(model.reading!.isInTune)
        XCTAssertNotNil(model.stringCents[1])
        play(880, into: model)
        XCTAssertNil(model.activeString)
        XCTAssertFalse(model.reading!.isMatch)

        model.mode = .alternate
        XCTAssertTrue(model.stringCents.isEmpty)
        model.alternate = Tuning.alternates.first { $0.name == "Drop D" }!
        play(73.42, into: model)
        XCTAssertEqual(model.activeString, 0)
        XCTAssertTrue(model.reading!.isInTune)

        model.mode = .chromatic
        play(880, into: model)
        XCTAssertEqual(model.reading?.note.fullName, "A5")
        model.receive(nil, at: .now + 5)
        model.receive(nil, at: .now + 5)
        XCTAssertNil(model.reading)
    }

    func testInputsResolveToDevices() {
        for input in AudioInput.available() {
            print("INPUT:", input.name, input.deviceID as Any)
            XCTAssertNotNil(input.deviceID, input.name)
        }
        XCTAssertNil(AudioInput(id: "no-such-device", name: "").deviceID)
    }

    /// Opens every connected input for real. Needs microphone access, so it is skipped without it.
    func testEveryInputDeliversAudio() throws {
        try XCTSkipUnless(AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, "No microphone access")
        for id in AudioInput.available().map({ Optional($0.id) }) + [nil, "no-such-device"] {
            let microphone = MicrophoneInput()
            let heard = expectation(description: id ?? "default")
            heard.assertForOverFulfill = false
            microphone.onPitch = { _ in heard.fulfill() }
            try microphone.start(inputID: id)
            wait(for: [heard], timeout: 5)
            microphone.stop()
        }
    }

    /// Writes screenshots of each mode to the temporary directory for a visual check.
    @MainActor func testRenderScreens() throws {
        let model = TunerModel()
        func save(_ name: String) throws {
            let view = NSHostingView(rootView: ContentView(model: model).background(Color(nsColor: .windowBackgroundColor)))
            view.frame = NSRect(x: 0, y: 0, width: 393, height: 660)
            let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.contentView = view
            RunLoop.main.run(until: .now + 0.4)
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let url = FileManager.default.temporaryDirectory.appending(path: "tuner-\(name).png")
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: url)
            print("SCREEN:", url.path)
        }
        model.mode = .chromatic
        play(449, into: model)
        try save("chromatic")
        model.mode = .standard
        for frequency in [82.4, 108.5, 146.9, 199.5] { play(frequency, into: model) }
        try save("standard")
        model.mode = .alternate
        model.alternate = Tuning.alternates.first { $0.name == "Half Step Down" }!
        play(880, into: model)
        try save("alternate")
    }
}
