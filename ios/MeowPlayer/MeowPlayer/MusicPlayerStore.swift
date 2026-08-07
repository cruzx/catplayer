import Foundation
import MediaPlayer
import UIKit

@MainActor
final class MusicPlayerStore: NSObject, ObservableObject {
    @Published private(set) var authorization: MPMediaLibraryAuthorizationStatus = .notDetermined
    @Published private(set) var track: NowPlayingTrack = .empty
    @Published private(set) var artwork: UIImage?
    @Published private(set) var playbackState: PlaybackDisplayState = .stopped
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var isSyncing = false
    @Published var danceEnabled = false

    private var player: MPMusicPlayerController?
    private var observers: [NSObjectProtocol] = []
    private var progressTimer: Timer?
    private var started = false

    var hasTrack: Bool { !track.id.isEmpty }

    func start() async {
        guard !started else { refresh() ; return }
        started = true
        authorization = MPMediaLibrary.authorizationStatus()
        if authorization == .notDetermined {
            authorization = await withCheckedContinuation { continuation in
                MPMediaLibrary.requestAuthorization { continuation.resume(returning: $0) }
            }
        }

        let player = MPMusicPlayerController.systemMusicPlayer
        self.player = player

        player.beginGeneratingPlaybackNotifications()
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: .MPMusicPlayerControllerNowPlayingItemDidChange,
            object: player,
            queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.refresh() } })
        observers.append(center.addObserver(
            forName: .MPMusicPlayerControllerPlaybackStateDidChange,
            object: player,
            queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.refresh() } })

        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) {
            [weak self] _ in Task { @MainActor in self?.refreshProgress() }
        }
        refresh()
    }

    func requestAuthorization() async {
        authorization = await withCheckedContinuation { continuation in
            MPMediaLibrary.requestAuthorization { continuation.resume(returning: $0) }
        }
        refresh()
    }

    func syncNow() async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        if authorization == .denied || authorization == .restricted {
            if let url = URL(string: UIApplication.openSettingsURLString) { await UIApplication.shared.open(url) }
            return
        }
        await start()
        refresh()
        // Music App 切回前台后 nowPlayingItem 偶尔会晚一拍到达，再补一次轻量刷新。
        try? await Task.sleep(for: .milliseconds(450))
        refresh()
    }

    func togglePlayback() {
        guard let player else { return }
        if player.playbackState == .playing { player.pause() }
        else { player.play() }
        refresh()
    }

    func previous() { player?.skipToPreviousItem() }
    func next() { player?.skipToNextItem() }

    func seek(to value: TimeInterval) {
        guard value.isFinite, value >= 0, track.duration > 0 else { return }
        player?.currentPlaybackTime = min(value, track.duration)
        refreshProgress()
        WidgetSnapshotStore.updateMusic(track: track, playback: playbackState, artwork: artwork)
    }

    func refresh() {
        authorization = MPMediaLibrary.authorizationStatus()
        guard let player else { return }
        playbackState = Self.mapPlaybackState(player.playbackState)
        if let item = player.nowPlayingItem {
            let persistentID = item.persistentID
            let storeID = item.playbackStoreID
            let identity = !storeID.isEmpty ? "store:\(storeID)" : "library:\(persistentID)"
            track = NowPlayingTrack(
                id: identity,
                title: item.title?.nonEmpty ?? "未知歌曲",
                artist: item.artist?.nonEmpty ?? item.albumArtist?.nonEmpty ?? "未知艺人",
                duration: max(0, item.playbackDuration)
            )
            artwork = item.artwork?.image(at: CGSize(width: 512, height: 512))
        } else {
            track = .empty
            artwork = nil
        }
        refreshProgress()
    }

    func refreshProgress() {
        guard let player else { return }
        currentTime = hasTrack ? max(0, player.currentPlaybackTime) : 0
        playbackState = Self.mapPlaybackState(player.playbackState)
    }

    static func mapPlaybackState(_ state: MPMusicPlaybackState) -> PlaybackDisplayState {
        switch state {
        case .playing, .seekingForward, .seekingBackward: return .playing
        case .paused: return .paused
        case .interrupted: return .interrupted
        default: return .stopped
        }
    }

    deinit {
        progressTimer?.invalidate()
        observers.forEach(NotificationCenter.default.removeObserver)
        player?.endGeneratingPlaybackNotifications()
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
