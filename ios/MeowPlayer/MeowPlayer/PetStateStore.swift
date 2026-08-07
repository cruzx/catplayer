import Foundation

@MainActor
final class PetStateStore: ObservableObject {
    @Published private(set) var stateData: Data?
    @Published private(set) var commandRevision = 0
    private(set) var pendingCommand: String?

    private let defaultsKey = "meow-player.pet-state.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        stateData = defaults.data(forKey: defaultsKey)
        if let data = stateData,
           var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            var parameters = root["parameters"] as? [String: Any] ?? [:]
            ["motionDebug", "motionStateMachine", "motionAction", "motionSpeed", "motionIntensity"]
                .forEach { parameters.removeValue(forKey: $0) }
            let cuteBounds: [String: ClosedRange<Double>] = [
                "headSize": 0.82...1.58,
                "chubbiness": 0.78...2.1,
                "legLength": 0.28...10.0,
                "earSize": 0.58...1.32,
                "eyeSize": 0.82...1.34,
            ]
            for (key, range) in cuteBounds {
                guard let value = (parameters[key] as? NSNumber)?.doubleValue else { continue }
                parameters[key] = min(max(value, range.lowerBound), range.upperBound)
            }
            root["parameters"] = parameters
            if let normalized = try? JSONSerialization.data(withJSONObject: root), normalized != data {
                stateData = normalized
                defaults.set(normalized, forKey: defaultsKey)
            }
        }
    }

    func save(jsonObject: Any) {
        guard JSONSerialization.isValidJSONObject(jsonObject),
              let data = try? JSONSerialization.data(withJSONObject: jsonObject) else { return }
        guard data != stateData else { return }
        stateData = data
        defaults.set(data, forKey: defaultsKey)
        WidgetSnapshotStore.updatePet(parameters: (jsonObject as? [String: Any])?["parameters"] as? [String: Any] ?? [:])
    }

    var jsonObject: Any? {
        guard let stateData else { return nil }
        return try? JSONSerialization.jsonObject(with: stateData)
    }

    var parameters: [String: Any] {
        (jsonObject as? [String: Any])?["parameters"] as? [String: Any] ?? [:]
    }

    func parameters(forCat index: Int) -> [String: Any] {
        guard index > 0 else { return parameters }
        let companions = (jsonObject as? [String: Any])?["companions"] as? [[String: Any]] ?? []
        return companions.indices.contains(index - 1) ? companions[index - 1] : [:]
    }

    func companionEnabled(_ index: Int) -> Bool {
        guard index > 0 else { return true }
        let values = (jsonObject as? [String: Any])?["companionEnabled"] as? [NSNumber] ?? []
        return values.indices.contains(index - 1) ? values[index - 1].boolValue : true
    }

    var scene: [String: Any] {
        (jsonObject as? [String: Any])?["scene"] as? [String: Any] ?? [:]
    }

    func double(_ key: String, fallback: Double, catIndex: Int = 0) -> Double {
        (parameters(forCat: catIndex)[key] as? NSNumber)?.doubleValue ?? fallback
    }

    func bool(_ key: String, fallback: Bool = false, catIndex: Int = 0) -> Bool {
        (parameters(forCat: catIndex)[key] as? NSNumber)?.boolValue ?? fallback
    }

    func string(_ key: String, fallback: String, catIndex: Int = 0) -> String {
        parameters(forCat: catIndex)[key] as? String ?? fallback
    }

    func sceneDouble(_ path: [String], fallback: Double) -> Double {
        var value: Any = scene
        for key in path {
            guard let dictionary = value as? [String: Any], let next = dictionary[key] else { return fallback }
            value = next
        }
        return (value as? NSNumber)?.doubleValue ?? fallback
    }

    func sceneBool(_ key: String, fallback: Bool = false) -> Bool {
        (scene[key] as? NSNumber)?.boolValue ?? fallback
    }

    func sceneString(_ key: String, fallback: String) -> String {
        scene[key] as? String ?? fallback
    }

    func updateParameter(_ key: String, value: Any, catIndex: Int = 0) {
        var root = (jsonObject as? [String: Any]) ?? Self.defaultState()
        if catIndex == 0 {
            var parameters = root["parameters"] as? [String: Any] ?? [:]
            parameters[key] = value
            root["parameters"] = parameters
        } else {
            var companions = root["companions"] as? [[String: Any]] ?? []
            while companions.count < 2 { companions.append([:]) }
            companions[catIndex - 1][key] = value
            root["companions"] = companions
        }
        save(jsonObject: root)
    }

    func updateAllCatsParameter(_ key: String, value: Any) {
        var root = (jsonObject as? [String: Any]) ?? Self.defaultState()
        var parameters = root["parameters"] as? [String: Any] ?? [:]
        parameters[key] = value
        root["parameters"] = parameters

        var companions = root["companions"] as? [[String: Any]] ?? []
        while companions.count < 2 { companions.append([:]) }
        for index in companions.indices {
            companions[index][key] = value
        }
        root["companions"] = companions
        save(jsonObject: root)
    }

    func selectCoat(_ id: String, catIndex: Int = 0) {
        guard let preset = Self.coatPresets[id] else { return }
        var root = (jsonObject as? [String: Any]) ?? Self.defaultState()
        var parameters = parameters(forCat: catIndex)
        parameters["coatId"] = id
        preset.forEach { parameters[$0.key] = $0.value }
        parameters["dynamicCoat"] = false
        if catIndex == 0 {
            root["parameters"] = parameters
        } else {
            var companions = root["companions"] as? [[String: Any]] ?? []
            while companions.count < 2 { companions.append([:]) }
            companions[catIndex - 1] = parameters
            root["companions"] = companions
        }
        save(jsonObject: root)
    }

    func setCompanionEnabled(_ index: Int, enabled: Bool) {
        guard index == 1 || index == 2 else { return }
        var root = (jsonObject as? [String: Any]) ?? Self.defaultState()
        var values = root["companionEnabled"] as? [Bool] ?? [true, true]
        while values.count < 2 { values.append(true) }
        values[index - 1] = enabled
        root["companionEnabled"] = values
        save(jsonObject: root)
    }

    func updateScene(_ key: String, value: Any) {
        var root = (jsonObject as? [String: Any]) ?? Self.defaultState()
        var scene = root["scene"] as? [String: Any] ?? [:]
        scene[key] = value
        root["scene"] = scene
        save(jsonObject: root)
    }

    func updateSceneGroup(_ group: String, key: String, value: Any) {
        var root = (jsonObject as? [String: Any]) ?? Self.defaultState()
        var scene = root["scene"] as? [String: Any] ?? [:]
        var values = scene[group] as? [String: Any] ?? [:]
        values[key] = value
        scene[group] = values
        root["scene"] = scene
        save(jsonObject: root)
    }

    func randomize() {
        pendingCommand = "randomizePet"
        commandRevision += 1
    }

    func consumeCommand() { pendingCommand = nil }

    func reset() {
        stateData = nil
        defaults.removeObject(forKey: defaultsKey)
    }

    private static func defaultState() -> [String: Any] {
        [
            "schema": "meow-player/pet-state@2",
            "parameters": [:],
            "companions": [[:], [:]],
            "companionEnabled": [true, true],
            "scene": [:],
        ]
    }

    private static let coatPresets: [String: [String: Any]] = [
        "orange": coat("tabby", "#f6dfbd", "#e6913f", "#ad5d22", body: (8.2, 0.24, 0.42), head: (18, 0.20, 0.28)),
        "greyTabby": coat("tabby", "#dfe1e4", "#8f959d", "#50565f", body: (10.4, 0.18, 0.66), head: (21, 0.17, 0.52)),
        "brownTabby": coat("tabby", "#dfcfb6", "#9a7448", "#563a22", body: (9.3, 0.21, 0.72), head: (20, 0.18, 0.58)),
        "cream": coat("tabby", "#f7ecd8", "#e3c493", "#c49a5e", body: (7.2, 0.28, 0.30), head: (16, 0.22, 0.20)),
        "tuxedo": coat("patch", "#f5f2ec", "#303137", "#484952", count: 7, scale: 1.42, irregularity: 0.74),
        "calico": coat("patch", "#f4efe4", "#e08c3c", "#35333a", count: 10, scale: 1.20, irregularity: 0.96),
        "tortoiseshell": coat("tortoiseshell", "#302625", "#cf7632", "#74412d", count: 10, scale: 0.92, irregularity: 1.08),
        "siamese": coat("points", "#eadbc0", "#735746", "#4e392e", count: 8, scale: 1.16, irregularity: 0.50),
        "black": coat("solid", "#292a31", "#3d3e48", "#202127", count: 5, scale: 1.70, irregularity: 0.38),
        "white": coat("solid", "#f4f0e9", "#fffdf8", "#ddd9d2", count: 5, scale: 1.75, irregularity: 0.32),
        "blueGrey": coat("solid", "#7e8796", "#a7aebb", "#697281", count: 6, scale: 1.62, irregularity: 0.42),
    ]

    private static func coat(
        _ pattern: String, _ base: String, _ colorA: String, _ colorB: String,
        count: Double = 12, scale: Double = 1.08, irregularity: Double = 0.72,
        body: (Double, Double, Double)? = nil,
        head: (Double, Double, Double)? = nil
    ) -> [String: Any] {
        var values: [String: Any] = [
            "dynamicCoatPattern": pattern,
            "dynamicCoatBase": base,
            "dynamicCoatA": colorA,
            "dynamicCoatB": colorB,
            "dynamicCoatCount": count,
            "dynamicCoatScale": scale,
            "dynamicCoatSoftness": 0,
            "dynamicCoatIrregularity": irregularity,
        ]
        if let body {
            values["dynamicCoatBodyDensity"] = body.0
            values["dynamicCoatBodyWidth"] = body.1
            values["dynamicCoatBodyIrregularity"] = body.2
        }
        if let head {
            values["dynamicCoatHeadDensity"] = head.0
            values["dynamicCoatHeadWidth"] = head.1
            values["dynamicCoatHeadIrregularity"] = head.2
        }
        return values
    }
}
