import SwiftUI
import WidgetKit

private let sharedSuite = "group.com.xiangchengjin.MeowPlayer"

struct MeowEntry: TimelineEntry {
    let date: Date
    let title: String
    let artist: String
    let isPlaying: Bool
    let artwork: Data?
    let coatID: String
    let eyeLeft: String
    let eyeRight: String
    let oddEyes: Bool
    let smallSceneSnapshot: Data?
    let mediumSceneSnapshot: Data?
}

struct MeowProvider: TimelineProvider {
    func placeholder(in context: Context) -> MeowEntry {
        MeowEntry(date: .now, title: "和小猫一起听歌", artist: "Meow Player", isPlaying: true, artwork: nil, coatID: "orange", eyeLeft: "#D99A2B", eyeRight: "#5B8FD4", oddEyes: false, smallSceneSnapshot: nil, mediumSceneSnapshot: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (MeowEntry) -> Void) {
        completion(readEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MeowEntry>) -> Void) {
        completion(Timeline(entries: [readEntry()], policy: .after(Date().addingTimeInterval(15 * 60))))
    }

    private func readEntry() -> MeowEntry {
        let defaults = UserDefaults(suiteName: sharedSuite)
        let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: sharedSuite)
        let legacyData = containerURL.flatMap { try? Data(contentsOf: $0.appendingPathComponent("pet-scene.png")) }
        return MeowEntry(
            date: .now,
            title: defaults?.string(forKey: "trackTitle") ?? "",
            artist: defaults?.string(forKey: "artist") ?? "",
            isPlaying: defaults?.string(forKey: "playbackState") == "playing",
            artwork: defaults?.data(forKey: "artwork"),
            coatID: defaults?.string(forKey: "coatId") ?? "orange",
            eyeLeft: defaults?.string(forKey: "eyeColor") ?? "#D99A2B",
            eyeRight: defaults?.string(forKey: "eyeColorRight") ?? "#5B8FD4",
            oddEyes: defaults?.bool(forKey: "oddEyes") ?? false,
            smallSceneSnapshot: containerURL.flatMap { try? Data(contentsOf: $0.appendingPathComponent("pet-scene-small.png")) } ?? legacyData,
            mediumSceneSnapshot: containerURL.flatMap { try? Data(contentsOf: $0.appendingPathComponent("pet-scene-medium.png")) } ?? legacyData
        )
    }
}

struct MeowWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MeowEntry

    var body: some View {
        Group {
            if family == .systemSmall {
                scene(data: entry.smallSceneSnapshot)
            } else {
                mediumLayout
            }
        }
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.98, green: 0.94, blue: 0.86), Color(red: 0.94, green: 0.91, blue: 0.84)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .widgetURL(URL(string: "meowplayer://open"))
    }

    private var mediumLayout: some View {
        GeometryReader { proxy in
            ZStack {
                scene(data: entry.mediumSceneSnapshot)
                    .frame(width: proxy.size.width * 1.42, height: proxy.size.height)
                    .offset(x: -proxy.size.width * 0.12)
                    .clipped()

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: entry.isPlaying ? "waveform" : "music.note")
                        Text(entry.isPlaying ? "正在播放" : "MEOW PLAYER")
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.orange)

                    Text(entry.title.isEmpty ? "小猫正在发呆" : entry.title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.black.opacity(0.88))
                        .lineLimit(2)
                        .minimumScaleFactor(0.76)

                    if !entry.artist.isEmpty {
                        Text(entry.artist)
                            .font(.caption)
                            .foregroundStyle(.black.opacity(0.60))
                            .lineLimit(1)
                    }
                }
                .shadow(color: .white.opacity(0.95), radius: 2)
                .frame(width: proxy.size.width * 0.36, alignment: .leading)
                .padding(.trailing, 14)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .clipped()
        }
    }

    @ViewBuilder private func scene(data: Data?) -> some View {
        if let data, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill().clipped()
        } else {
            ZStack {
                Color(red: 0.98, green: 0.94, blue: 0.86)
                PetBadge(entry: entry).scaleEffect(1.25)
            }
        }
    }

}

private struct PetBadge: View {
    let entry: MeowEntry
    private var coat: Color {
        switch entry.coatID {
        case "black": return Color(red: 0.16, green: 0.15, blue: 0.17)
        case "white": return Color(red: 0.94, green: 0.92, blue: 0.86)
        case "blueGrey": return Color(red: 0.48, green: 0.54, blue: 0.6)
        case "greyTabby": return Color(red: 0.56, green: 0.58, blue: 0.61)
        case "brownTabby": return Color(red: 0.59, green: 0.44, blue: 0.29)
        case "cream": return Color(red: 0.89, green: 0.77, blue: 0.58)
        default: return Color(red: 0.9, green: 0.55, blue: 0.25)
        }
    }
    var body: some View {
        ZStack {
            Ellipse().fill(Color.brown.opacity(0.12)).frame(width: 76, height: 18).offset(y: 43)
            Ellipse().fill(coat).frame(width: 70, height: 74).offset(y: 18)
            Circle().fill(coat).frame(width: 76, height: 76).offset(y: -14)
            Triangle().fill(coat).frame(width: 27, height: 32).rotationEffect(.degrees(-16)).offset(x: -25, y: -48)
            Triangle().fill(coat).frame(width: 27, height: 32).rotationEffect(.degrees(16)).offset(x: 25, y: -48)
            HStack(spacing: 13) {
                eye(Color(hex: entry.eyeLeft))
                eye(Color(hex: entry.oddEyes ? entry.eyeRight : entry.eyeLeft))
            }.offset(y: -14)
            Circle().fill(Color.pink.opacity(0.9)).frame(width: 8, height: 6).offset(y: 1)
            HStack(spacing: 23) {
                Capsule().fill(coat).frame(width: 19, height: 36)
                Capsule().fill(coat).frame(width: 19, height: 36)
            }.offset(y: 40)
        }
    }
    private func eye(_ color: Color) -> some View {
        Circle().fill(.white).frame(width: 24, height: 28).overlay(Circle().fill(color).frame(width: 12, height: 15).overlay(Circle().fill(.white).frame(width: 4).offset(x: -2, y: -3)))
    }
}

private struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in path.move(to: CGPoint(x: rect.midX, y: 0)); path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY)); path.addLine(to: CGPoint(x: 0, y: rect.maxY)); path.closeSubpath() }
    }
}

private extension Color {
    init(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let value = UInt64(clean, radix: 16) ?? 0xD99A2B
        self.init(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
}

@main
struct MeowPlayerWidget: Widget {
    let kind = "MeowPlayerWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MeowProvider()) { entry in MeowWidgetView(entry: entry) }
            .configurationDisplayName("Meow Player")
            .description("让你的小猫和当前歌曲待在桌面。")
            .supportedFamilies([.systemSmall, .systemMedium])
            .contentMarginsDisabled()
    }
}
