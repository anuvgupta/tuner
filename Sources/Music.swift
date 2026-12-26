import Foundation

/// Pitches are MIDI note numbers (A4 = 69 = 440 Hz). Fractions are allowed, so 0.01 = 1 cent.
enum Pitch {
    static func midi(fromFrequency frequency: Double) -> Double {
        69 + 12 * log2(frequency / 440)
    }

    static func frequency(fromMidi midi: Double) -> Double {
        440 * pow(2, (midi - 69) / 12)
    }
}

struct Note: Equatable {
    /// Letter plus accidental, e.g. "E" or "B♭".
    let name: String
    let octave: Int
    let midi: Int

    var frequency: Double { Pitch.frequency(fromMidi: Double(midi)) }
    var fullName: String { "\(name)\(octave)" }

    private static let sharpNames = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
    private static let letterOffsets: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]

    init(midi: Int) {
        self.midi = midi
        name = Self.sharpNames[((midi % 12) + 12) % 12]
        octave = Int((Double(midi) / 12).rounded(.down)) - 1
    }

    /// Parses scientific pitch notation such as "E2", "F#3" or "Bb3".
    init?(_ text: String) {
        guard let letter = text.first, let base = Self.letterOffsets[letter],
              let digit = text.last, let octave = digit.wholeNumberValue else { return nil }
        let accidental: (symbol: String, shift: Int)
        switch text.dropFirst().dropLast() {
        case "": accidental = ("", 0)
        case "#": accidental = ("♯", 1)
        case "b": accidental = ("♭", -1)
        default: return nil
        }
        name = "\(letter)\(accidental.symbol)"
        self.octave = octave
        midi = (octave + 1) * 12 + base + accidental.shift
    }
}

struct Tuning: Identifiable, Equatable {
    let name: String
    /// Low (6th) string to high (1st) string.
    let strings: [Note]

    var id: String { name }
    var summary: String { strings.map(\.name).joined(separator: " ") }

    init(_ name: String, _ notes: String) {
        self.name = name
        strings = notes.split(separator: " ").compactMap { Note(String($0)) }
    }

    /// A sound further than this from every string is not treated as one of the strings.
    static let matchWindowCents = 250.0

    struct Match: Equatable {
        let stringIndex: Int
        let cents: Double
        var isWithinWindow: Bool { abs(cents) <= Tuning.matchWindowCents }
    }

    /// The closest string to a pitch, and how far the pitch is from it.
    func closestString(toMidi midi: Double) -> Match {
        let offsets = strings.map { (midi - Double($0.midi)) * 100 }
        let index = offsets.indices.min { abs(offsets[$0]) < abs(offsets[$1]) }!
        return Match(stringIndex: index, cents: offsets[index])
    }

    static let standard = Tuning("Standard", "E2 A2 D3 G3 B3 E4")

    static let alternates = [
        Tuning("Drop D", "D2 A2 D3 G3 B3 E4"),
        Tuning("Double Drop D", "D2 A2 D3 G3 B3 D4"),
        Tuning("DADGAD", "D2 A2 D3 G3 A3 D4"),
        Tuning("Half Step Down", "Eb2 Ab2 Db3 Gb3 Bb3 Eb4"),
        Tuning("Whole Step Down", "D2 G2 C3 F3 A3 D4"),
        Tuning("Drop C♯", "C#2 G#2 C#3 F#3 A#3 D#4"),
        Tuning("Drop C", "C2 G2 C3 F3 A3 D4"),
        Tuning("Open C", "C2 G2 C3 G3 C4 E4"),
        Tuning("Open D", "D2 A2 D3 F#3 A3 D4"),
        Tuning("Open D Minor", "D2 A2 D3 F3 A3 D4"),
        Tuning("Open E", "E2 B2 E3 G#3 B3 E4"),
        Tuning("Open G", "D2 G2 D3 G3 B3 D4"),
        Tuning("Open A", "E2 A2 E3 A3 C#4 E4"),
        Tuning("All Fourths", "E2 A2 D3 G3 C4 F4"),
        Tuning("New Standard", "C2 G2 D3 A3 E4 G4"),
        Tuning("Baritone B", "B1 E2 A2 D3 F#3 B3"),
    ]
}
