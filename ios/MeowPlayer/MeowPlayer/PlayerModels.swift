import Foundation
import CloudKit
import CryptoKit
import SwiftUI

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

enum PlazaSharingPreference: String { case undecided, sharing, browseOnly }
enum PlazaConnectionState: String { case connecting, online, offline, iCloudRequired }

struct PlazaPresence: Identifiable, Equatable {
    let id: String, catName: String
    let appearance: [String: String]
    let trackTitle: String, artist: String
    let isPlaying: Bool, trackHash: String
    let lastSeenAt: Date, isSelf: Bool
    var isFresh: Bool { Date().timeIntervalSince(lastSeenAt) < 120 }
    var bridgeObject: [String: Any] { ["id": id, "catName": catName, "appearance": appearance, "trackTitle": trackTitle, "artist": artist, "isPlaying": isPlaying, "trackHash": trackHash, "lastSeenAt": lastSeenAt.timeIntervalSince1970, "isSelf": isSelf] }
}

enum PlazaPrivacy {
    static let allowedAppearanceKeys = [
        "coatId", "pose", "eyeColor", "oddEyes", "eyeColorRight",
        "headSize", "chubbiness", "legLength", "earSize", "eyeSize", "eyeSpacing",
        "irisScale", "irisHighlightScale", "wateryEyes", "wateryEyeShape",
        "tailLength", "tailCurl", "fluffy", "furFluff", "outlineJitter",
    ]
    static func appearance(from parameters: [String: Any]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: allowedAppearanceKeys.compactMap { key in
            guard let value = parameters[key] else { return nil }
            let text = clean(String(describing: value), limit: 32)
            return text.isEmpty ? nil : (key, text)
        })
    }
    static func clean(_ value: String, limit: Int = 80) -> String {
        String(String.UnicodeScalarView(value.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }).prefix(limit))
    }
    static func hash(_ value: String) -> String { SHA256.hash(data: Data(value.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() }
    static func catName(for stableID: String) -> String {
        let first = ["橘子", "草莓", "奶油", "桃子", "栗子", "白桃", "豆沙", "芝麻"]
        let last = ["团子", "布丁", "糯米", "泡芙", "铃铛", "小丸", "饭团", "棉花"]
        let bytes = Array(SHA256.hash(data: Data(stableID.utf8)))
        return first[Int(bytes[0]) % first.count] + last[Int(bytes[1]) % last.count]
    }
}

@MainActor final class PlazaStore: ObservableObject {
    @Published var isPresented = false
    @Published var records: [PlazaPresence] = []
    @Published var connectionState: PlazaConnectionState = .offline
    @Published var selectedPresence: PlazaPresence?
    @Published var sharingPreference: PlazaSharingPreference { didSet { UserDefaults.standard.set(sharingPreference.rawValue, forKey: "meow-player.plaza-sharing") } }
    private let container = CKContainer.default()
    private var refreshTask: Task<Void, Never>?, heartbeatTask: Task<Void, Never>?
    private var queryCursor: CKQueryOperation.Cursor?
    private var stableID = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
    private var latestMusic: (NowPlayingTrack, PlaybackDisplayState) = (.empty, .stopped)
    private var latestAppearance: [String: String] = [:]

    init() {
        sharingPreference = PlazaSharingPreference(rawValue: UserDefaults.standard.string(forKey: "meow-player.plaza-sharing") ?? "") ?? .undecided
        isPresented = ProcessInfo.processInfo.arguments.contains("--show-plaza")
    }
    func enter(track: NowPlayingTrack, playback: PlaybackDisplayState, parameters: [String: Any]) {
        isPresented = true; updateLocal(track: track, playback: playback, parameters: parameters)
        ensureOwnPresence()
        refreshTask?.cancel(); heartbeatTask?.cancel()
        refreshTask = Task { [weak self] in while !Task.isCancelled { await self?.refresh(); try? await Task.sleep(for: .seconds(20)) } }
        heartbeatTask = Task { [weak self] in while !Task.isCancelled { await self?.publish(); try? await Task.sleep(for: .seconds(30)) } }
    }
    func leave() { isPresented = false; refreshTask?.cancel(); heartbeatTask?.cancel(); refreshTask = nil; heartbeatTask = nil }
    func pause() { refreshTask?.cancel(); heartbeatTask?.cancel(); refreshTask = nil; heartbeatTask = nil }
    func resume() { if isPresented { enter(track: latestMusic.0, playback: latestMusic.1, parameters: latestAppearance) } }
    func updateLocal(track: NowPlayingTrack, playback: PlaybackDisplayState, parameters: [String: Any]) {
        latestMusic = (track, playback); latestAppearance = PlazaPrivacy.appearance(from: parameters)
        if isPresented && sharingPreference == .sharing { Task { await publish() } }
    }
    func select(id: String) { selectedPresence = records.first { $0.id == id } }
    func refresh() async {
        connectionState = .connecting
        do {
            guard try await container.accountStatus() == .available else { connectionState = .iCloudRequired; keepOnlySelf(); return }
            let query = CKQuery(recordType: "PlazaPresence", predicate: NSPredicate(format: "lastSeenAt > %@", Date().addingTimeInterval(-120) as NSDate))
            query.sortDescriptors = [NSSortDescriptor(key: "lastSeenAt", ascending: false)]
            let result = try await container.publicCloudDatabase.records(matching: query, resultsLimit: 48)
            let remote = result.matchResults.compactMap { try? $0.1.get() }.compactMap(decode).filter(\.isFresh)
            records = mergedWithOwn(remote)
            queryCursor = result.queryCursor
            connectionState = .online
        } catch { connectionState = .offline; keepOnlySelf() }
    }
    func loadMore() async {
        guard let queryCursor else { return }
        do {
            let result = try await container.publicCloudDatabase.records(continuingMatchFrom: queryCursor, resultsLimit: 48)
            let added = result.matchResults.compactMap { try? $0.1.get() }.compactMap(decode).filter(\.isFresh)
            let existing = Set(records.map(\.id)); records.append(contentsOf: added.filter { !existing.contains($0.id) })
            ensureOwnPresence()
            self.queryCursor = result.queryCursor
        } catch { connectionState = .offline }
    }
    func publish() async {
        guard isPresented, sharingPreference == .sharing else { return }
        do {
            guard try await container.accountStatus() == .available else { connectionState = .iCloudRequired; return }
            stableID = PlazaPrivacy.hash(try await container.userRecordID().recordName)
            let recordID = CKRecord.ID(recordName: "presence-\(stableID)")
            let record = (try? await container.publicCloudDatabase.record(for: recordID)) ?? CKRecord(recordType: "PlazaPresence", recordID: recordID)
            record["userHash"] = stableID; record["catName"] = PlazaPrivacy.catName(for: stableID)
            record["appearanceJSON"] = (try? JSONSerialization.data(withJSONObject: latestAppearance)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            record["trackTitle"] = PlazaPrivacy.clean(latestMusic.0.id.isEmpty ? "" : latestMusic.0.title)
            record["artist"] = PlazaPrivacy.clean(latestMusic.0.id.isEmpty ? "" : latestMusic.0.artist)
            record["isPlaying"] = latestMusic.1 == .playing ? 1 : 0
            record["trackHash"] = latestMusic.0.id.isEmpty ? "" : PlazaPrivacy.hash(latestMusic.0.title + "|" + latestMusic.0.artist)
            record["lastSeenAt"] = Date(); record["dataVersion"] = 1; record["appVersion"] = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1"
            _ = try await container.publicCloudDatabase.save(record); await refresh()
        } catch { connectionState = .offline; keepOnlySelf() }
    }
    private func decode(_ record: CKRecord) -> PlazaPresence? {
        guard let id = record["userHash"] as? String, let name = record["catName"] as? String, let seen = record["lastSeenAt"] as? Date else { return nil }
        let text = record["appearanceJSON"] as? String ?? "{}"
        let look = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: String] ?? [:]
        return PlazaPresence(id: id, catName: PlazaPrivacy.clean(name, limit: 16), appearance: look, trackTitle: PlazaPrivacy.clean(record["trackTitle"] as? String ?? ""), artist: PlazaPrivacy.clean(record["artist"] as? String ?? ""), isPlaying: (record["isPlaying"] as? NSNumber)?.boolValue ?? false, trackHash: record["trackHash"] as? String ?? "", lastSeenAt: seen, isSelf: id == stableID)
    }
    private func keepOnlySelf() {
        records = [ownPresence()]
    }
    private func ownPresence() -> PlazaPresence {
        PlazaPresence(id: stableID, catName: PlazaPrivacy.catName(for: stableID), appearance: latestAppearance, trackTitle: latestMusic.0.id.isEmpty ? "" : latestMusic.0.title, artist: latestMusic.0.id.isEmpty ? "" : latestMusic.0.artist, isPlaying: latestMusic.1 == .playing, trackHash: latestMusic.0.id.isEmpty ? "" : PlazaPrivacy.hash(latestMusic.0.title + latestMusic.0.artist), lastSeenAt: Date(), isSelf: true)
    }
    private func mergedWithOwn(_ remote: [PlazaPresence]) -> [PlazaPresence] {
        if remote.contains(where: { $0.id == stableID }) { return remote }
        return [ownPresence()] + remote
    }
    private func ensureOwnPresence() { records = mergedWithOwn(records.filter { $0.id != stableID }) }
}
