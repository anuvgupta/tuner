import SwiftUI

struct ContentView: View {
    @Bindable var model: TunerModel

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Picker("Mode", selection: $model.mode) {
                    ForEach(TunerMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if model.mode == .alternate { tuningPicker }

                switch model.status {
                case .denied, .failed: MicrophoneProblem(model: model)
                default:
                    ReadingView(model: model)
                    if let tuning = model.tuning { StringList(model: model, tuning: tuning) }
                }

                if model.status != .denied { inputPicker }
            }
            .padding(20)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var inputPicker: some View {
        HStack {
            Label("Input", systemImage: "mic").foregroundStyle(.secondary)
            Spacer()
            Picker("Input", selection: Binding(
                get: { model.connectedInputID },
                set: { model.inputID = $0 }
            )) {
                Text("System Default").tag(String?.none)
                ForEach(model.inputs) { Text($0.name).tag(String?.some($0.id)) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
        }
        .font(.callout)
    }

    private var tuningPicker: some View {
        Picker("Tuning", selection: Binding(
            get: { model.alternate.id },
            set: { id in model.alternate = Tuning.alternates.first { $0.id == id } ?? model.alternate }
        )) {
            ForEach(Tuning.alternates) { Text("\($0.name)  (\($0.summary))").tag($0.id) }
        }
        .pickerStyle(.menu)
        .labelsHidden()
    }
}

/// The large note name, meter and instruction.
private struct ReadingView: View {
    let model: TunerModel

    var body: some View {
        let reading = model.reading
        let shown = reading?.isMatch == true ? reading : nil
        VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(title).font(.system(size: 96, weight: .semibold, design: .rounded))
                if let shown {
                    Text("\(shown.note.octave)").font(.title.weight(.medium)).foregroundStyle(.secondary)
                }
            }
            .frame(height: 110)
            .foregroundStyle(shown?.isInTune == true ? Color.green : .primary)

            CentsMeter(cents: shown?.cents, height: 36)

            Text(instruction)
                .font(.headline)
                .foregroundStyle(shown?.isInTune == true ? Color.green : .primary)
            Text(detail)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .opacity(reading == nil || model.isSounding ? 1 : 0.5)
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        guard let reading = model.reading else { return "–" }
        return reading.isMatch ? reading.note.name : "?"
    }

    private var instruction: String {
        guard let reading = model.reading else {
            return model.tuning == nil ? "Play a note" : "Play a string"
        }
        guard reading.isMatch else { return "Not close to any string" }
        if reading.isInTune { return "In tune" }
        return reading.cents < 0 ? "Too low, tune up" : "Too high, tune down"
    }

    private var detail: String {
        guard let reading = model.reading else { return " " }
        let hertz = String(format: "%.1f Hz", reading.frequency)
        guard reading.isMatch else {
            let heard = Note(midi: Int(Pitch.midi(fromFrequency: reading.frequency).rounded()))
            return "Heard \(heard.fullName), \(hertz). Closest string is \(reading.note.fullName)."
        }
        return "\(centsText(reading.cents))  ·  \(hertz)  ·  target \(String(format: "%.1f", reading.note.frequency))"
    }
}

/// One row per string showing how close it was when last played.
private struct StringList: View {
    let model: TunerModel
    let tuning: Tuning

    var body: some View {
        VStack(spacing: 6) {
            ForEach(tuning.strings.indices, id: \.self) { index in
                let note = tuning.strings[index]
                let cents = model.stringCents[index]
                let isActive = model.activeString == index
                let isInTune = cents.map { abs($0) <= TunerModel.inTuneCents } ?? false
                HStack(spacing: 12) {
                    Text("\(tuning.strings.count - index)")
                        .font(.caption).foregroundStyle(.secondary).frame(width: 12)
                    Text(note.fullName).font(.headline).frame(width: 40, alignment: .leading)
                    CentsMeter(cents: cents, height: 16)
                    Group {
                        if isInTune {
                            Label(centsText(cents!), systemImage: "checkmark").labelStyle(.titleAndIcon)
                        } else {
                            Text(cents.map(centsText) ?? "–")
                        }
                    }
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(isInTune ? Color.green : .secondary)
                    .frame(width: 76, alignment: .trailing)
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(Color.accentColor.opacity(isActive ? 0.18 : 0), in: .rect(cornerRadius: 8))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// A flat-to-sharp scale spanning 50 cents each way. Larger offsets sit at the end of the scale.
private struct CentsMeter: View {
    let cents: Double?
    let height: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let half = proxy.size.width / 2
            let zone = half * TunerModel.inTuneCents / 50
            ZStack {
                Capsule().fill(.quaternary).frame(height: 4)
                RoundedRectangle(cornerRadius: 3).fill(Color.green.opacity(0.3)).frame(width: zone * 2)
                if let cents {
                    Capsule()
                        .fill(abs(cents) <= TunerModel.inTuneCents ? Color.green : .orange)
                        .frame(width: 5)
                        .offset(x: (half - 3) * max(-1, min(1, cents / 50)))
                        .animation(.easeOut(duration: 0.12), value: cents)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

private struct MicrophoneProblem: View {
    let model: TunerModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "mic.slash").font(.largeTitle).foregroundStyle(.secondary)
            switch model.status {
            case .failed(let message): Text(message)
            default:
                Text("Guitar Tuner needs the microphone to hear your guitar. Turn it on in Settings.")
                Button("Open Settings") { openURL(settingsURL) }
            }
            Button("Try Again") { Task { await model.start() } }
        }
        .multilineTextAlignment(.center)
        .padding(.top, 60)
    }

    private var settingsURL: URL {
        #if os(macOS)
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!
        #else
        URL(string: UIApplication.openSettingsURLString)!
        #endif
    }
}

private func centsText(_ cents: Double) -> String {
    let rounded = Int(cents.rounded())
    return rounded == 0 ? "0¢" : String(format: "%+d¢", rounded)
}
