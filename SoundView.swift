import SwiftUI

struct SoundView: View {
    @EnvironmentObject var sound: SoundModel
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    presets
                    Curve(settings: sound.s).frame(height: 90)
                    bands
                    VStack(spacing: 12) {
                        row("Sub", value: $sound.s.sub, range: -12...12, unit: "dB")
                        row("Puff", value: $sound.s.puff, range: -12...12, unit: "dB")
                        row("Punch", value: $sound.s.punch, range: -12...12, unit: "dB")
                        row("Clarity", value: $sound.s.clarity, range: -12...12, unit: "dB")
                    }
                    Divider()
                    VStack(spacing: 12) {
                        row("Reverb", value: $sound.s.reverb, range: 0...60, unit: "%")
                    }
                    Divider()
                    VStack(spacing: 12) {
                        row("Volume", value: $sound.s.volume, range: -12...18, unit: "dB")
                        Toggle("Stop crackling", isOn: $sound.s.autoHeadroom)
                        Text("Lowers the level as you boost, so turn your phone up. Off is louder but can distort.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .navigationTitle("Sound")
            .alert("Save preset", isPresented: $naming) {
                TextField("Name", text: $name)
                Button("Save") { sound.savePreset(named: name); name = "" }
                Button("Cancel", role: .cancel) { name = "" }
            }
        }
    }

    private var presets: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(Preset.builtIn) { preset in
                    Button(preset.name) { sound.apply(preset) }
                }
                ForEach(sound.saved) { preset in
                    Button(preset.name) { sound.apply(preset) }
                        .contextMenu {
                            Button("Delete", role: .destructive) {
                                sound.saved.removeAll { $0.name == preset.name }
                            }
                        }
                }
                Button { naming = true } label: { Label("Save", systemImage: "plus") }
            }
            .buttonStyle(.bordered)
        }
    }

    private var bands: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                ForEach(Bands.freqs.indices, id: \.self) { i in
                    VStack(spacing: 6) {
                        Text(String(format: "%+.1f", sound.s.gains[i]))
                            .font(.caption2.monospacedDigit())
                            .onTapGesture { sound.s.gains[i] = 0 }
                        Slider(value: $sound.s.gains[i], in: -15...15, step: 0.5)
                            .frame(width: 220)
                            .rotationEffect(.degrees(-90))
                            .frame(width: 44, height: 220)
                        Text(label(Bands.freqs[i]))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.bottom, 8)
        }
    }

    private func row(_ title: String, value: Binding<Float>, range: ClosedRange<Float>, unit: String) -> some View {
        HStack {
            Text(title).frame(width: 70, alignment: .leading)
            Slider(value: value, in: range)
            Text(String(format: unit == "x" ? "%.2f" : "%.0f", value.wrappedValue) + " " + unit)
                .font(.caption.monospacedDigit())
                .frame(width: 58, alignment: .trailing)
        }
    }

    private func label(_ hz: Float) -> String {
        hz >= 1000 ? String(format: "%gk", Double(hz) / 1000) : String(Int(hz))
    }
}

/// Graph of the combined EQ.
struct Curve: View {
    let settings: SoundSettings

    var body: some View {
        GeometryReader { geo in
            let filters = Response.filters(settings)
            Path { path in
                for (i, hz) in Response.points.enumerated() {
                    let x = geo.size.width * CGFloat(i) / CGFloat(Response.points.count - 1)
                    let db = max(-30, min(30, Response.decibels(filters, at: hz)))
                    let y = geo.size.height * CGFloat(0.5 - db / 60)
                    if i == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
            }
            .stroke(Color.purple, lineWidth: 2)
        }
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
