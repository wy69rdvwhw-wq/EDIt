import AVFoundation

/// Makes a copy of a video with the equalizer applied to its sound.
enum Renderer {
    struct Failure: LocalizedError {
        let text: String
        var errorDescription: String? { text }
    }

    static func make(video: URL, settings: SoundSettings) async throws -> URL {
        let temp = FileManager.default.temporaryDirectory
        let id = String(UUID().uuidString.prefix(6))
        let original = temp.appendingPathComponent("audio-\(id).m4a")
        let boosted = temp.appendingPathComponent("boost-\(id).m4a")
        let result = temp.appendingPathComponent("BassClip-\(id).mp4")
        defer {
            try? FileManager.default.removeItem(at: original)
            try? FileManager.default.removeItem(at: boosted)
        }

        let asset = AVURLAsset(url: video)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard !tracks.isEmpty else { throw Failure(text: "This video has no sound.") }
        try await export(asset, preset: AVAssetExportPresetAppleM4A, to: original, type: .m4a)
        try process(original, to: boosted, settings)
        try await merge(asset, audio: boosted, to: result)
        return result
    }

    private static func export(_ asset: AVAsset, preset: String, to url: URL, type: AVFileType) async throws {
        try? FileManager.default.removeItem(at: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw Failure(text: "This video cannot be exported.")
        }
        session.outputURL = url
        session.outputFileType = type
        await session.export()
        if session.status != .completed {
            throw session.error ?? Failure(text: "Export failed. Keep the app open and try again.")
        }
    }

    /// Runs the sound through the same equalizer chain as Puffy, without playing it.
    private static func process(_ input: URL, to output: URL, _ s: SoundSettings) throws {
        let source = try AVAudioFile(forReading: input)
        let filters = Response.filters(s)
        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        let mixer = AVAudioMixerNode()
        let eq = AVAudioUnitEQ(numberOfBands: filters.count)
        let reverb = AVAudioUnitReverb()
        [node, mixer, eq, reverb].forEach { engine.attach($0) }

        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2) else {
            throw Failure(text: "Audio format problem.")
        }
        engine.connect(node, to: mixer, format: source.processingFormat)
        engine.connect(mixer, to: eq, format: format)
        engine.connect(eq, to: reverb, format: format)
        engine.connect(reverb, to: engine.mainMixerNode, format: format)

        for (band, filter) in zip(eq.bands, filters) {
            switch filter.kind {
            case .peak: band.filterType = .parametric
            case .lowShelf: band.filterType = .lowShelf
            case .highShelf: band.filterType = .highShelf
            }
            band.frequency = filter.freq
            band.bandwidth = filter.width
            band.gain = filter.gain
            band.bypass = filter.gain == 0
        }
        let headroom = s.autoHeadroom ? Response.peak(s) : 0
        eq.globalGain = max(-60, min(24, s.volume - headroom))
        reverb.loadFactoryPreset(.largeHall)
        reverb.wetDryMix = s.reverb

        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        try engine.start()
        defer { engine.stop() }
        node.scheduleFile(source, at: nil, completionHandler: nil)
        node.play()

        let file = try AVAudioFile(forWriting: output, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 256000
        ], commonFormat: .pcmFormatFloat32, interleaved: false)

        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096) else {
            throw Failure(text: "Not enough memory.")
        }
        let total = AVAudioFramePosition(Double(source.length) / source.processingFormat.sampleRate * 44100)
        var done: AVAudioFramePosition = 0
        var stalls = 0
        while done < total {
            let count = AVAudioFrameCount(min(4096, total - done))
            let status = try engine.renderOffline(count, to: buffer)
            if status == .success, buffer.frameLength > 0, let channels = buffer.floatChannelData {
                // Cut anything above the maximum, so the saved file is what you hear.
                for c in 0..<Int(buffer.format.channelCount) {
                    for i in 0..<Int(buffer.frameLength) {
                        channels[c][i] = min(0.95, max(-0.95, channels[c][i]))
                    }
                }
                try file.write(from: buffer)
                done += AVAudioFramePosition(buffer.frameLength)
            } else {
                stalls += 1
                if status == .error || stalls > 1000 { throw Failure(text: "Could not process the sound.") }
            }
        }
    }

    /// Puts the new sound on the picture.
    private static func merge(_ video: AVAsset, audio: URL, to url: URL) async throws {
        let sound = AVURLAsset(url: audio)
        guard let picture = try await video.loadTracks(withMediaType: .video).first,
              let track = try await sound.loadTracks(withMediaType: .audio).first else {
            throw Failure(text: "Could not read the video.")
        }
        let range = try await picture.load(.timeRange)
        let transform = try await picture.load(.preferredTransform)
        let audioRange = try await track.load(.timeRange)

        let mix = AVMutableComposition()
        guard let newPicture = mix.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let newSound = mix.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw Failure(text: "Could not build the video.")
        }
        try newPicture.insertTimeRange(range, of: picture, at: .zero)
        newPicture.preferredTransform = transform
        let length = CMTimeMinimum(audioRange.duration, range.duration)
        try newSound.insertTimeRange(CMTimeRange(start: audioRange.start, duration: length), of: track, at: .zero)

        do {
            // Keeps the picture quality untouched.
            try await export(mix, preset: AVAssetExportPresetPassthrough, to: url, type: .mp4)
        } catch {
            try await export(mix, preset: AVAssetExportPresetHighestQuality, to: url, type: .mp4)
        }
    }
}
