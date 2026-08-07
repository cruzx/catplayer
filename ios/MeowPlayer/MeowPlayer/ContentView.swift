import SwiftUI
import UIKit

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var music: MusicPlayerStore
    @EnvironmentObject private var petState: PetStateStore
    @EnvironmentObject private var plaza: PlazaStore
    @State private var showEditor = ProcessInfo.processInfo.arguments.contains("--show-editor")
    @State private var showingPoseMenu = false
    @State private var selectedPoseCat = 0
    @State private var showPlazaPrivacy = false

    private let poses = [
        ("standing", "站立"), ("loaf", "面包"), ("containerCrouch", "猫窝"),
        ("stretch", "伸懒腰"), ("biped", "双足"), ("slouchSit", "坐下"),
        ("humanSit", "瘫坐"), ("sideFlat", "侧卧"), ("banana", "香蕉"),
    ]

    var body: some View {
        ZStack {
            Color(red: 0.937, green: 0.914, blue: 0.867).ignoresSafeArea()

            PetWebView(
                mode: plaza.isPresented ? .plaza : .player,
                playbackState: music.playbackState,
                trackID: music.track.id,
                danceEnabled: music.danceEnabled,
                isRendering: !showEditor
            )
            .environmentObject(petState)
            .environmentObject(plaza)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()

            if plaza.isPresented { plazaOverlay } else { playerOverlay }
        }
        .fullScreenCover(isPresented: $showEditor) {
            NativePetEditor(isPresented: $showEditor)
                .environmentObject(music)
                .environmentObject(petState)
                .environmentObject(plaza)
        }
        .onChange(of: showEditor) { _, isShowing in
            if !isShowing { music.refresh() }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            if plaza.isPresented { plaza.enter(track: music.track, playback: music.playbackState, parameters: petState.parameters) }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: plaza.isPresented) { _, active in
            guard active else { return }
            if plaza.sharingPreference == .undecided { showPlazaPrivacy = true }
            else { plaza.enter(track: music.track, playback: music.playbackState, parameters: petState.parameters) }
        }
        .onChange(of: music.track) { _, track in plaza.updateLocal(track: track, playback: music.playbackState, parameters: petState.parameters) }
        .onChange(of: music.playbackState) { _, state in plaza.updateLocal(track: music.track, playback: state, parameters: petState.parameters) }
        .onChange(of: scenePhase) { _, phase in
            UIApplication.shared.isIdleTimerDisabled = phase == .active
            if phase == .active { plaza.resume() } else { plaza.pause() }
        }
        .sheet(isPresented: $showPlazaPrivacy) { privacySheet }
        .sheet(item: $plaza.selectedPresence) { PlazaCatCard(presence: $0) }
    }

    private var playerOverlay: some View {
        VStack(spacing: 0) {
            header.frame(height: 52).zIndex(2)
            if showingPoseMenu {
                compactPosePanel
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(1)
            }
            Spacer(minLength: 0)
            PlayerCard().environmentObject(music).padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 8)
        }
        .animation(.snappy(duration: 0.24), value: showingPoseMenu)
    }

    private var plazaOverlay: some View {
        VStack {
            HStack {
                Button { plaza.leave() } label: { Label("返回", systemImage: "chevron.left") }
                    .buttonStyle(.borderedProminent).tint(.white.opacity(0.9)).foregroundStyle(.black)
                Spacer()
                Text(plaza.connectionState == .online ? "在线 \(plaza.records.count)" : plaza.connectionState == .iCloudRequired ? "请登录 iCloud" : "离线浏览")
                    .font(.footnote.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                Menu {
                    Button("公开播放状态", systemImage: plaza.sharingPreference == .sharing ? "checkmark" : "circle") {
                        plaza.sharingPreference = .sharing
                        Task { await plaza.publish() }
                    }
                    Button("只浏览", systemImage: plaza.sharingPreference == .browseOnly ? "checkmark" : "circle") {
                        plaza.sharingPreference = .browseOnly
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 36, height: 36).background(.ultraThinMaterial, in: Circle())
                }.foregroundStyle(.primary)
            }.padding(.horizontal, 16).padding(.top, 8)
            Spacer()
        }
    }

    private var privacySheet: some View {
        VStack(spacing: 18) {
            Image(systemName: "house.and.flag.fill").font(.system(size: 48)).foregroundStyle(.orange)
            Text("进入猫屋广场").font(.title2.bold())
            Text("分享时会公开你的猫咪外观和当前姿势、系统生成的猫名、歌曲名、歌手和播放状态。不会上传封面、播放进度、媒体库 ID 或 Apple 账号信息。")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("进入并分享") { choosePlaza(.sharing) }.buttonStyle(.borderedProminent).tint(.orange)
            Button("只浏览") { choosePlaza(.browseOnly) }.buttonStyle(.bordered)
            Button("暂不进入", role: .cancel) { showPlazaPrivacy = false; plaza.leave() }
        }.padding(28).presentationDetents([.medium])
    }

    private func choosePlaza(_ preference: PlazaSharingPreference) {
        plaza.sharingPreference = preference; showPlazaPrivacy = false
        plaza.enter(track: music.track, playback: music.playbackState, parameters: petState.parameters)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text("MEOW PLAYER").font(.caption.weight(.black))
                Text("和小猫一起听歌").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            poseMenu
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

    private var poseMenu: some View {
        Button {
            showingPoseMenu = true
        } label: {
            Label("动作", systemImage: "pawprint.fill")
                .labelStyle(.iconOnly)
                .frame(width: 38, height: 38)
        }
        .buttonStyle(.bordered)
        .tint(.orange)
        .accessibilityLabel("选择小猫动作")
    }

    private var compactPosePanel: some View {
        let selected = petState.string(
            "pose",
            fallback: selectedPoseCat == 0 ? "stretch" : selectedPoseCat == 1 ? "loaf" : "standing",
            catIndex: selectedPoseCat
        )
        let availablePoses = selectedPoseCat == 0
            ? poses
            : poses.filter { $0.0 != "containerCrouch" }
        return VStack(spacing: 10) {
            HStack(spacing: 12) {
                Picker("选择猫咪", selection: $selectedPoseCat) {
                    Text("猫咪 1").tag(0)
                    Text("猫咪 2").tag(1)
                    Text("猫咪 3").tag(2)
                }
                .pickerStyle(.segmented)
                Button { showingPoseMenu = false } label: {
                    Image(systemName: "xmark")
                        .font(.caption.bold())
                        .frame(width: 30, height: 30)
                        .background(Color.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    compactActionButton(
                        title: "玩耍",
                        icon: "hare.fill",
                        selected: music.danceEnabled
                    ) {
                        music.danceEnabled.toggle()
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                    ForEach(availablePoses, id: \.0) { pose in
                        compactActionButton(
                            title: pose.1,
                            icon: poseIcon(pose.0),
                            selected: !music.danceEnabled && selected == pose.0
                        ) {
                            music.danceEnabled = false
                            petState.updateParameter("pose", value: pose.0, catIndex: selectedPoseCat)
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                    }
                }
                .padding(.horizontal, 1)
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.5), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.10), radius: 16, y: 6)
    }

    private func compactActionButton(
        title: String,
        icon: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.headline)
                Text(title).font(.caption.weight(.semibold)).lineLimit(1)
            }
            .foregroundStyle(selected ? Color.white : Color.primary)
            .frame(width: 70, height: 58)
            .background(selected ? Color.orange : Color.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption2).foregroundStyle(.white)
                        .padding(5)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func poseIcon(_ id: String) -> String {
        switch id {
        case "standing": "figure.stand"
        case "loaf": "takeoutbag.and.cup.and.straw.fill"
        case "containerCrouch": "shippingbox.fill"
        case "stretch": "figure.flexibility"
        case "biped": "figure.arms.open"
        case "slouchSit": "figure.seated.side"
        case "humanSit": "sofa.fill"
        case "sideFlat": "bed.double.fill"
        case "banana": "moon.fill"
        default: "pawprint.fill"
        }
    }
}

private struct PlazaCatCard: View {
    let presence: PlazaPresence
    var body: some View {
        VStack(spacing: 14) {
            Circle().fill(recordGradient).frame(width: 86, height: 86).overlay(Image(systemName: "music.note").font(.title).foregroundStyle(.white))
            Text(presence.catName).font(.title2.bold())
            Text(presence.trackTitle.isEmpty ? "正在发呆" : presence.trackTitle).font(.headline)
            if !presence.artist.isEmpty { Text(presence.artist).foregroundStyle(.secondary) }
            Label(presence.isFresh ? "刚刚在线" : "已离开", systemImage: "circle.fill").font(.footnote).foregroundStyle(presence.isFresh ? .green : .secondary)
        }.padding(30).presentationDetents([.height(340)])
    }
    private var recordGradient: LinearGradient {
        let value = presence.trackHash.utf8.reduce(0) { ($0 &* 31) &+ Int($1) }
        return LinearGradient(colors: [Color(hue: Double(abs(value % 360))/360, saturation: 0.7, brightness: 0.9), .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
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
                if !music.hasTrack {
                    Button {
                        Task { await music.syncNow() }
                    } label: {
                        HStack(spacing: 5) {
                            if music.isSyncing { ProgressView().controlSize(.small) }
                            else { Image(systemName: "arrow.triangle.2.circlepath") }
                            Text("同步")
                        }
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(.white.opacity(0.82), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.orange)
                    .disabled(music.isSyncing)
                    .accessibilityLabel("同步 Apple Music 当前歌曲")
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
