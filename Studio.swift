import AVFoundation
import Combine
import Photos

final class Studio: ObservableObject {
    @Published private(set) var source: URL?
    @Published private(set) var result: URL?
    @Published private(set) var player: AVPlayer?
    @Published private(set) var madeWith: SoundSettings?
    @Published private(set) var working = false
    @Published var message: String?

    /// Copies a picked video somewhere the app can keep reading it.
    static func copy(_ url: URL) -> URL? {
        let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension
        let target = FileManager.default.temporaryDirectory
            .appendingPathComponent("input-\(UUID().uuidString.prefix(6)).\(ext)")
        do {
            try FileManager.default.copyItem(at: url, to: target)
            return target
        } catch {
            return nil
        }
    }

    func load(_ url: URL?) {
        guard let url else {
            message = "Could not open that video. If it is in iCloud, download it first."
            return
        }
        player?.pause()
        remove(source)
        remove(result)
        source = url
        result = nil
        madeWith = nil
        show(url)
    }

    func make(_ settings: SoundSettings) {
        guard let source, !working else { return }
        working = true
        player?.pause()
        Task.detached {
            do {
                let url = try await Renderer.make(video: source, settings: settings)
                await MainActor.run {
                    self.remove(self.result)
                    self.result = url
                    self.madeWith = settings
                    self.working = false
                    self.show(url)
                    self.player?.play()
                }
            } catch {
                let text = error.localizedDescription
                await MainActor.run {
                    self.working = false
                    self.message = text
                }
            }
        }
    }

    func saveToPhotos() {
        guard let url = result else { return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async {
                    self.message = "Allow adding photos in Settings, or use Share instead."
                }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }) { ok, _ in
                DispatchQueue.main.async {
                    self.message = ok ? "Saved to Photos." : "Could not save. Use Share instead."
                }
            }
        }
    }

    private func show(_ url: URL) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        player = AVPlayer(url: url)
    }

    private func remove(_ url: URL?) {
        if let url { try? FileManager.default.removeItem(at: url) }
    }
}
