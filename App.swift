import SwiftUI

@main
struct BassClipApp: App {
    @StateObject private var studio = Studio()
    @StateObject private var sound = SoundModel()

    var body: some Scene {
        WindowGroup {
            TabView {
                VideoView()
                    .tabItem { Label("Video", systemImage: "film") }
                SoundView()
                    .tabItem { Label("Sound", systemImage: "slider.vertical.3") }
            }
            .environmentObject(studio)
            .environmentObject(sound)
            .preferredColorScheme(.dark)
            .tint(.purple)
        }
    }
}
