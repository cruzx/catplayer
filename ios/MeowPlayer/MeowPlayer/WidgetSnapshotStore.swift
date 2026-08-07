import Foundation
import UIKit
import WidgetKit

enum WidgetSnapshotStore {
    static let suite = "group.com.xiangchengjin.MeowPlayer"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: suite) }
    private static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suite)
    }

    static func updateSceneSnapshot(_ image: UIImage) {
        guard let containerURL else { return }

        // Widget families need different camera crops. A single shared image
        // makes the square widget cut off the cat while the wide widget looks
        // overly zoomed. Keep each composition as its own rendered asset.
        let variants: [(name: String, aspect: CGFloat, zoom: CGFloat, pixels: CGSize)] = [
            ("pet-scene-small.png", 1, 1.82, CGSize(width: 1000, height: 1000)),
            // The medium widget places this square close-up in its left pane.
            ("pet-scene-medium.png", 1, 2.24, CGSize(width: 1200, height: 1200)),
        ]
        for variant in variants {
            let framed = image.centerCropped(toAspectRatio: variant.aspect, zoom: variant.zoom, outputSize: variant.pixels)
            try? framed.pngData()?.write(to: containerURL.appendingPathComponent(variant.name), options: .atomic)
        }

        // Retain the legacy file so an already cached widget timeline can
        // transition without briefly showing the illustrated placeholder.
        let legacy = image.centerCropped(toAspectRatio: 1.6, zoom: 1.80, outputSize: CGSize(width: 800, height: 500))
        try? legacy.pngData()?.write(to: containerURL.appendingPathComponent("pet-scene.png"), options: .atomic)
        defaults?.set(Date().timeIntervalSince1970, forKey: "sceneSnapshotUpdatedAt")
        WidgetCenter.shared.reloadTimelines(ofKind: "MeowPlayerWidget")
    }

    static func updateMusic(track: NowPlayingTrack, playback: PlaybackDisplayState, artwork: UIImage?) {
        guard let defaults else { return }
        defaults.set(track.id.isEmpty ? "" : track.title, forKey: "trackTitle")
        defaults.set(track.id.isEmpty ? "" : track.artist, forKey: "artist")
        defaults.set(playback.rawValue, forKey: "playbackState")
        defaults.set(Date().timeIntervalSince1970, forKey: "updatedAt")
        if let artwork,
           let data = artwork.preparingThumbnail(of: CGSize(width: 256, height: 256))?.pngData() {
            defaults.set(data, forKey: "artwork")
        } else {
            defaults.removeObject(forKey: "artwork")
        }
        WidgetCenter.shared.reloadTimelines(ofKind: "MeowPlayerWidget")
    }

    static func updatePet(parameters: [String: Any]) {
        guard let defaults else { return }
        for key in ["coatId", "eyeColor", "eyeColorRight"] {
            if let value = parameters[key] as? String { defaults.set(value, forKey: key) }
        }
        defaults.set((parameters["oddEyes"] as? NSNumber)?.boolValue ?? false, forKey: "oddEyes")
        WidgetCenter.shared.reloadTimelines(ofKind: "MeowPlayerWidget")
    }
}

private extension UIImage {
    func centerCropped(toAspectRatio targetAspect: CGFloat, zoom: CGFloat, outputSize: CGSize) -> UIImage {
        let sourceAspect = size.width / size.height
        let crop: CGRect
        if sourceAspect > targetAspect {
            let width = size.height * targetAspect
            crop = CGRect(x: (size.width - width) / 2, y: 0, width: width, height: size.height)
        } else {
            let height = size.width / targetAspect
            crop = CGRect(x: 0, y: (size.height - height) / 2, width: size.width, height: height)
        }

        let zoomedSize = CGSize(width: crop.width / zoom, height: crop.height / zoom)
        let zoomedCrop = CGRect(
            x: crop.midX - zoomedSize.width / 2,
            y: crop.midY - zoomedSize.height / 2,
            width: zoomedSize.width,
            height: zoomedSize.height
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: outputSize, format: format).image { _ in
            draw(in: CGRect(
                x: -zoomedCrop.minX * outputSize.width / zoomedCrop.width,
                y: -zoomedCrop.minY * outputSize.height / zoomedCrop.height,
                width: size.width * outputSize.width / zoomedCrop.width,
                height: size.height * outputSize.height / zoomedCrop.height
            ))
        }
    }
}
