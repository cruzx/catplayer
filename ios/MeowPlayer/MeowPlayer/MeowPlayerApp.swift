import SwiftUI

@main
struct MeowPlayerApp: App {
    @StateObject private var music = MusicPlayerStore()
    @StateObject private var petState = PetStateStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(music)
                .environmentObject(petState)
                .preferredColorScheme(.light)
                .task {
                    #if targetEnvironment(simulator)
                    if ProcessInfo.processInfo.arguments.contains("--skip-music-auth") { return }
                    #endif
                    if !ProcessInfo.processInfo.arguments.contains("--skip-music-auth") {
                        await music.start()
                    }
                }
        }
    }
}
