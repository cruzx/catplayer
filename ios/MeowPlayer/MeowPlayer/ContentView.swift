import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var music: MusicPlayerStore
    @EnvironmentObject private var petState: PetStateStore
    @State private var showEditor = ProcessInfo.processInfo.arguments.contains("--show-editor")

    var body: some View {
        ZStack {
            Color(red: 0.937, green: 0.914, blue: 0.867).ignoresSafeArea()

            PetWebView(
                mode: .player,
                playbackState: music.playbackState,
                trackID: music.track.id,
                danceEnabled: music.danceEnabled,
                isRendering: !showEditor
            )
            .environmentObject(petState)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()

            VStack(spacing: 0) {
                header
                    .frame(height: 52)
                    .zIndex(2)

                Spacer(minLength: 0)

                PlayerCard()
                    .environmentObject(music)
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .padding(.bottom, 8)
            }
        }
        .fullScreenCover(isPresented: $showEditor) {
            NativePetEditor(isPresented: $showEditor)
                .environmentObject(music)
                .environmentObject(petState)
        }
        .onChange(of: showEditor) { _, isShowing in
            if !isShowing { music.refresh() }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text("MEOW PLAYER").font(.caption.weight(.black))
                Text("和小猫一起听歌").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle(isOn: $music.danceEnabled) {
                Image(systemName: "figure.dance")
            }
            .toggleStyle(.button)
            .buttonStyle(.bordered)
            .tint(.orange)
            .accessibilityLabel("音乐舞蹈")

            Button { showEditor = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.headline)
                    .frame(width: 38, height: 38)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0.35, green: 0.57, blue: 0.34))
            .accessibilityLabel("编辑小猫与场景")
        }
        .padding(.horizontal, 18)
        .background(Color.clear)
    }
}

private struct PlayerCard: View {
    @EnvironmentObject private var music: MusicPlayerStore
    @State private var draggingProgress: Double?

    private var displayedProgress: Double { draggingProgress ?? music.currentTime }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                artwork
                VStack(alignment: .leading, spacing: 3) {
                    Text(music.track.title).font(.headline).lineLimit(1)
                    Text(music.track.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            if music.authorization == .denied || music.authorization == .restricted {
                Button("允许访问 Apple Music") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
            } else {
                progress
                HStack(spacing: 34) {
                    Button(action: music.previous) { Image(systemName: "backward.fill") }
                    Button(action: music.togglePlayback) {
                        Image(systemName: music.playbackState == .playing ? "pause.fill" : "play.fill")
                            .font(.title2)
                            .frame(width: 46, height: 46)
                            .background(Circle().fill(Color.orange))
                            .foregroundStyle(.white)
                    }
                    Button(action: music.next) { Image(systemName: "forward.fill") }
                }
                .font(.title3)
                .foregroundStyle(Color(red: 0.30, green: 0.25, blue: 0.20))
                .buttonStyle(.plain)
            }
        }
        .padding(14)
    }

    private var artwork: some View {
        Group {
            if let image = music.artwork {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Color(red: 0.95, green: 0.69, blue: 0.37)
                    Image(systemName: "music.note").font(.title).foregroundStyle(.white)
                }
            }
        }
        .frame(width: 58, height: 58)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var progress: some View {
        VStack(spacing: 3) {
            Slider(
                value: Binding(
                    get: { min(displayedProgress, max(music.track.duration, 1)) },
                    set: { draggingProgress = $0 }
                ),
                in: 0...max(music.track.duration, 1),
                onEditingChanged: { editing in
                    if !editing, let value = draggingProgress { music.seek(to: value); draggingProgress = nil }
                }
            )
            .disabled(!music.hasTrack)
            .tint(.orange)
            HStack {
                Text(TimeDisplay.string(displayedProgress))
                Spacer()
                Text(TimeDisplay.string(music.track.duration))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }
}
