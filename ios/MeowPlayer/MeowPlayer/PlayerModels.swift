import Foundation

enum PlaybackDisplayState: String, Equatable {
    case playing
    case paused
    case stopped
    case interrupted
}

struct NowPlayingTrack: Equatable, Identifiable {
    let id: String
    let title: String
    let artist: String
    let duration: TimeInterval

    static let empty = NowPlayingTrack(
        id: "",
        title: "在 Apple Music 中开始播放",
        artist: "小猫会在这里陪你听歌",
        duration: 0
    )
}

enum TimeDisplay {
    static func string(_ value: TimeInterval) -> String {
        guard value.isFinite, value >= 0 else { return "0:00" }
        let seconds = Int(value.rounded(.down))
        return "\(seconds / 60):" + String(format: "%02d", seconds % 60)
    }
}
