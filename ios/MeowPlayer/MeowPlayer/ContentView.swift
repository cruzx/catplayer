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
            Button { showEditor = true } label: {
                Image(systemName: "tshirt.fill")
                    .font(.headline)
                    .frame(width: 38, height: 38)
            }
            .buttonStyle(.bordered)
            .tint(.orange)
            .accessibilityLabel("编辑小猫与场景")
        }
        .padding(.horizontal, 18)
        .background(Color.clear)
    }
}

private struct PlayerCard: View {
    @EnvironmentObject private var music: MusicPlayerStore
    @EnvironmentObject private var petState: PetStateStore
    @State private var draggingProgress: Double?
    @State private var showingPoseMenu = false

    private let poses = [
        ("standing", "站立"), ("loaf", "面包"), ("containerCrouch", "猫窝"),
        ("stretch", "伸懒腰"), ("biped", "双足"), ("slouchSit", "坐下"),
        ("sideFlat", "侧卧"), ("banana", "香蕉"),
    ]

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
                HStack(spacing: 7) {
                    poseMenu
                    Toggle(isOn: $music.danceEnabled) {
                        Image(systemName: "figure.dance")
                            .frame(width: 38, height: 38)
                    }
                    .toggleStyle(.button)
                    .buttonStyle(.bordered)
                    .tint(.orange)
                    .accessibilityLabel("小猫动态互动")
                }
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
                            .frame(width: 72, height: 54)
                            .background {
                                Capsule(style: .continuous)
                                    .fill(Color.white.opacity(0.96))
                                    .shadow(color: .black.opacity(0.09), radius: 12, y: 6)
                            }
                            .foregroundStyle(.black)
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

    private var poseMenu: some View {
        let selected = petState.string("pose", fallback: "stretch")
        return Button {
            showingPoseMenu.toggle()
        } label: {
            Label("动作", systemImage: "pawprint.fill")
                .labelStyle(.iconOnly)
                .frame(width: 38, height: 38)
        }
        .buttonStyle(.bordered)
        .tint(.orange)
        .accessibilityLabel("选择小猫动作")
        .popover(isPresented: $showingPoseMenu, arrowEdge: .bottom) {
            VStack(spacing: 0) {
                ForEach(poses, id: \.0) { pose in
                    Button {
                        music.danceEnabled = false
                        petState.updateParameter("pose", value: pose.0)
                        showingPoseMenu = false
                    } label: {
                        HStack(spacing: 12) {
                            Text(pose.1)
                            Spacer(minLength: 24)
                            Image(systemName: "checkmark")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.orange)
                                .opacity(selected == pose.0 ? 1 : 0)
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(width: 190)
            .padding(.vertical, 6)
            .presentationCompactAdaptation(.popover)
        }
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
            SeekBar(
                value: Binding(
                    get: { min(displayedProgress, max(music.track.duration, 1)) },
                    set: { draggingProgress = $0 }
                ),
                maximum: max(music.track.duration, 1),
                onCommit: {
                    if let value = draggingProgress {
                        music.seek(to: value)
                        draggingProgress = nil
                    }
                }
            )
            .allowsHitTesting(music.hasTrack)
            .opacity(music.hasTrack ? 1 : 0.45)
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

private struct SeekBar: View {
    @Binding var value: Double
    let maximum: Double
    let onCommit: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let progress = min(max(value / max(maximum, 1), 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.38)).frame(height: 4)
                Capsule().fill(Color.white).frame(width: width * progress, height: 4)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        value = min(max(gesture.location.x / width, 0), 1) * maximum
                    }
                    .onEnded { _ in onCommit() }
            )
        }
        .frame(height: 24)
        .accessibilityLabel("播放进度")
        .accessibilityValue(TimeDisplay.string(value))
    }
}
