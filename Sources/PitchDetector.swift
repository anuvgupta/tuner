import Accelerate

/// Finds the fundamental of a monophonic sound using the YIN algorithm.
///
/// YIN looks for the shortest delay at which the signal repeats itself. That suits guitar: the low
/// strings often have harmonics louder than the fundamental, which misleads simple FFT peak-picking.
struct PitchDetector {
    let sampleRate: Double
    /// Samples compared at each lag: about 85 ms, whatever the sample rate.
    let windowSize: Int
    let minLag: Int
    let maxLag: Int
    /// Number of samples `detect` needs.
    let frameSize: Int

    /// Sounds quieter than this (RMS, about -60 dBFS) are ignored.
    var silenceThreshold: Float = 0.001
    /// How imperfect the repetition may be; lower rejects more noise.
    var aperiodicityThreshold: Float = 0.15

    init(sampleRate: Double, minFrequency: Double = 40, maxFrequency: Double = 1400) {
        self.sampleRate = sampleRate
        minLag = Int(sampleRate / maxFrequency)
        maxLag = Int(sampleRate / minFrequency)
        windowSize = Int(sampleRate * 0.085)
        frameSize = windowSize + maxLag + 1
    }

    /// The frequency in Hz, or nil if the frame is silent or has no clear pitch.
    func detect(_ frame: [Float]) -> Double? {
        precondition(frame.count >= frameSize)

        // Remove any DC offset, which would hide quiet signals.
        let samples = vDSP.add(-vDSP.mean(frame), frame)
        guard vDSP.rootMeanSquare(samples) > silenceThreshold else { return nil }

        // difference[lag]: how much the signal differs from itself shifted by `lag`.
        // normalized[lag]: the same relative to the average over all shorter lags.
        var difference = [Float](repeating: 0, count: maxLag + 2)
        var normalized = [Float](repeating: 1, count: maxLag + 2)
        var runningSum: Float = 0
        samples.withUnsafeBufferPointer { buffer in
            let base = buffer.baseAddress!
            for lag in 1...(maxLag + 1) {
                vDSP_distancesq(base, 1, base + lag, 1, &difference[lag], vDSP_Length(windowSize))
                runningSum += difference[lag]
                normalized[lag] = runningSum > 0 ? difference[lag] * Float(lag) / runningSum : 1
            }
        }

        // Take the first dip below the threshold and follow it to its bottom. Taking the first,
        // rather than the deepest, avoids reporting an octave too low.
        guard var lag = (minLag...maxLag).first(where: { normalized[$0] < aperiodicityThreshold }) else { return nil }
        while lag < maxLag, normalized[lag + 1] < normalized[lag] { lag += 1 }
        // At either edge of the range this is not a real dip: the pitch lies outside it.
        guard lag > minLag, lag < maxLag else { return nil }

        // Fit a parabola through the bottom of the dip for sub-sample precision.
        let (a, b, c) = (Double(difference[lag - 1]), Double(difference[lag]), Double(difference[lag + 1]))
        let curvature = a - 2 * b + c
        let shift = curvature > 0 ? max(-1, min(1, (a - c) / (2 * curvature))) : 0
        return sampleRate / (Double(lag) + shift)
    }
}

/// Splits a continuous stream of samples into overlapping frames and runs the detector on each.
struct PitchStream {
    private let hopSize: Int
    private let detector: PitchDetector
    private var pending: [Float] = []

    var sampleRate: Double { detector.sampleRate }

    init(sampleRate: Double) {
        detector = PitchDetector(sampleRate: sampleRate)
        hopSize = detector.windowSize / 2
    }

    /// Returns one result per completed frame; nil results are frames with no clear pitch.
    mutating func append(_ samples: [Float]) -> [Double?] {
        pending += samples
        var results: [Double?] = []
        while pending.count >= detector.frameSize {
            results.append(detector.detect(Array(pending.prefix(detector.frameSize))))
            pending.removeFirst(hopSize)
        }
        return results
    }
}

/// Steadies the reading: takes a running median, and ignores one-off jumps to a different note.
struct PitchStabilizer {
    private var history: [Double] = []
    private var misses = 0
    private var outliers = 0

    /// Takes a pitch as a MIDI number, or nil for no pitch. Returns the steadied pitch.
    mutating func add(_ midi: Double?) -> Double? {
        guard let midi else {
            misses += 1
            if misses >= 3 { self = PitchStabilizer() }
            return nil
        }
        misses = 0
        if let current = median, abs(midi - current) > 0.8 {
            outliers += 1
            if outliers < 2 { return history.count > 1 ? current : nil }
            history = []
        }
        outliers = 0
        history.append(midi)
        if history.count > 7 { history.removeFirst() }
        return history.count > 1 ? median : nil
    }

    private var median: Double? {
        history.isEmpty ? nil : history.sorted()[history.count / 2]
    }
}
