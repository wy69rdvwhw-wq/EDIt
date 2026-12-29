import AVKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct VideoView: View {
    @EnvironmentObject var studio: Studio
    @EnvironmentObject var sound: SoundModel
    @State private var photos = false
    @State private var files = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let player = studio.player {
                        VideoPlayer(player: player)
                            .frame(height: 380)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    } else {
                        Text("Pick a video to start.")
                            .foregroundStyle(.secondary)
                            .frame(height: 200)
                    }
                    HStack {
                        Button { photos = true } label: { Label("Photos", systemImage: "photo") }
                        Button { files = true } label: { Label("Files", systemImage: "folder") }
                    }
                    .buttonStyle(.bordered)
                    .disabled(studio.working)

                    if studio.source != nil {
                        presets
                        HStack {
                            Text("Volume")
                            Slider(value: $sound.s.volume, in: -12...18)
                            Text(String(format: "%+.0f dB", sound.s.volume))
                                .font(.caption.monospacedDigit())
                                .frame(width: 52, alignment: .trailing)
                        }
                        .disabled(studio.working)
                        if studio.working {
                            ProgressView("Making your video. Keep the app open.")
                        } else {
                            Button("Make bass video") { studio.make(sound.s) }
                                .buttonStyle(.borderedProminent)
                        }
                    }

                    if let url = studio.result, !studio.working {
                        if studio.madeWith != sound.s {
                            Text("Sound changed. Tap Make bass video again.")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                        HStack {
                            Button { studio.saveToPhotos() } label: {
                                Label("Save to Photos", systemImage: "square.and.arrow.down")
                            }
                            ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding()
            }
            .navigationTitle("BassClip")
            .sheet(isPresented: $photos) {
                PhotoPicker { studio.load($0) }.ignoresSafeArea()
            }
            .sheet(isPresented: $files) {
                FilePicker { studio.load($0) }.ignoresSafeArea()
            }
            .alert("BassClip", isPresented: Binding(
                get: { studio.message != nil },
                set: { if !$0 { studio.message = nil } })) {
                Button("OK") {}
            } message: {
                Text(studio.message ?? "")
            }
        }
    }

    private var presets: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(Preset.builtIn + sound.saved) { preset in
                    Button(preset.name) { sound.apply(preset) }
                }
            }
            .buttonStyle(.bordered)
        }
    }
}

struct PhotoPicker: UIViewControllerRepresentable {
    let onPick: (URL?) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .videos
        config.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onPick: (URL?) -> Void
        init(onPick: @escaping (URL?) -> Void) { self.onPick = onPick }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard let provider = results.first?.itemProvider else { return }
            let onPick = self.onPick
            provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { url, _ in
                // The file only exists inside this block, so copy it now.
                let copy = url.flatMap { Studio.copy($0) }
                DispatchQueue.main.async { onPick(copy) }
            }
        }
    }
}

struct FilePicker: UIViewControllerRepresentable {
    let onPick: (URL?) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.movie], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL?) -> Void
        init(onPick: @escaping (URL?) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls.first.flatMap { Studio.copy($0) })
        }
    }
}
