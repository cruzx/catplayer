import SwiftUI
import UIKit

struct NativePetEditor: View {
    @Binding var isPresented: Bool
    @EnvironmentObject private var music: MusicPlayerStore
    @EnvironmentObject private var petState: PetStateStore
    @State private var tab: EditorTab = .shape
    @State private var selectedCat = 0
    @State private var scope: EditorScope = .cats

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                PetWebView(
                    mode: .editor,
                    playbackState: music.playbackState,
                    trackID: music.track.id,
                    danceEnabled: false,
                    isRendering: true
                )
                .environmentObject(petState)
                .frame(height: 310)
                .background(Color.meowCanvas)
                .accessibilityLabel("小猫实时预览，可单指旋转并触摸小猫")

                Picker("编辑对象", selection: $scope) {
                    ForEach(EditorScope.allCases) { item in
                        Label(item.title, systemImage: item.icon).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 8)

                if scope == .cats {
                    VStack(spacing: 10) {
                        Picker("选择小猫", selection: $selectedCat) {
                            Text("猫咪 1").tag(0)
                            Text("猫咪 2").tag(1)
                            Text("猫咪 3").tag(2)
                        }
                        .pickerStyle(.segmented)

                        selectedCatVisibility

                        Picker("编辑类别", selection: $tab) {
                            ForEach(EditorTab.allCases) { item in Text(item.title).tag(item) }
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "globe.asia.australia.fill")
                            .foregroundStyle(.orange)
                        Text("场景设置会同时作用于三只猫咪")
                            .font(.footnote.weight(.medium))
                        Spacer()
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                }

                ScrollView {
                    VStack(spacing: 14) {
                        if scope == .scene {
                            sceneControls
                        } else {
                            switch tab {
                            case .shape: shapeControls
                            case .coat: coatControls
                            case .face: faceControls
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 28)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .background(Color.meowPaper)
            .navigationTitle(scope == .cats ? "编辑我的小猫" : "编辑全局场景")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if scope == .cats {
                        Button("随机") { petState.randomize() }
                            .accessibilityHint("随机生成新的体型、花色与姿势")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { isPresented = false }.fontWeight(.semibold)
                }
            }
        }
        .tint(.orange)
    }

    @ViewBuilder private var selectedCatVisibility: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("猫咪 \(selectedCat + 1)")
                    .font(.subheadline.weight(.semibold))
                Text(selectedCat == 0 ? "主猫始终显示" : "控制这只伙伴猫是否出现在主界面")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if selectedCat > 0 {
                Toggle("显示", isOn: Binding(
                    get: { petState.companionEnabled(selectedCat) },
                    set: { petState.setCompanionEnabled(selectedCat, enabled: $0) }
                ))
                .labelsHidden()
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 50)
        .background(.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 14))
    }

    private var shapeControls: some View {
        Group {
            NativeSection(title: "姿势") {
                NativeChipGrid(
                    items: editorPoseOptions,
                    selected: petState.string(
                        "pose",
                        fallback: selectedCat == 1 ? "loaf" : "standing",
                        catIndex: selectedCat
                    )
                ) {
                    petState.updateParameter("pose", value: $0, catIndex: selectedCat)
                }
            }
            NativeSection(title: "体型") {
                ParameterSlider("头身比", key: "headSize", range: 0.82...1.58, fallback: 1.22)
                ParameterSlider("圆润度", key: "chubbiness", range: 0.78...2.1, fallback: 1.35)
                ParameterSlider("腿长", key: "legLength", range: 0.28...10.0, fallback: 0.62)
                ParameterSlider("耳朵大小", key: "earSize", range: 0.58...1.32, fallback: 0.82)
                ParameterSlider("尾巴长度", key: "tailLength", range: 0.05...4.5, fallback: 0.95)
                ParameterSlider("尾巴卷曲", key: "tailCurl", range: -0.75...2.25, fallback: 0.35)
            }
            NativeSection(title: "容器姿势") {
                ParameterSlider("容器大小", key: "containerSize", range: 0.7...1.6, fallback: 1)
                ParameterToggle("柔软贴合", key: "containerSoftBody", fallback: true)
                ParameterToggle("软体碰撞", key: "containerSoftCollision")
            }
        }
    }

    private var coatControls: some View {
        Group {
            NativeSection(title: "花色") {
                NativeChipGrid(items: coatOptions, selected: petState.string("coatId", fallback: selectedCat == 0 ? "orange" : selectedCat == 1 ? "cream" : "greyTabby", catIndex: selectedCat)) {
                    petState.selectCoat($0, catIndex: selectedCat)
                }
            }
            NativeSection(title: "毛发与描边") {
                Toggle("全部猫咪炸毛", isOn: Binding(
                    get: { petState.bool("fluffy", catIndex: 0) },
                    set: { petState.updateAllCatsParameter("fluffy", value: $0) }
                )).frame(minHeight: 44)
                NativeSlider(title: "全局炸毛程度", value: Binding(
                    get: { petState.double("furFluff", fallback: 0.9, catIndex: 0) },
                    set: { petState.updateAllCatsParameter("furFluff", value: $0) }
                ), range: 0.15...3)
                ParameterSlider("手绘线条", key: "outlineJitter", range: 0...1, fallback: 0.25)
            }
        }
    }

    private var faceControls: some View {
        Group {
            NativeSection(title: "眼睛") {
                ParameterSlider("眼睛大小", key: "eyeSize", range: 0.82...1.34, fallback: 1.16)
                ParameterSlider("眼距", key: "eyeSpacing", range: 0.55...1.5, fallback: 1)
                ParameterSlider("瞳孔大小", key: "irisScale", range: 0.1...1.3, fallback: 0.65)
                ParameterSlider("高光大小", key: "irisHighlightScale", range: 1...2.4, fallback: 1)
                NativeColorRow("左眼颜色", key: "eyeColor", fallback: "#d99a2b")
                ParameterToggle("异瞳", key: "oddEyes")
                if petState.bool("oddEyes", catIndex: selectedCat) {
                    NativeColorRow("右眼颜色", key: "eyeColorRight", fallback: "#5b8fd4")
                }
                ParameterToggle("泪眼", key: "wateryEyes")
                if petState.bool("wateryEyes", catIndex: selectedCat) {
                    ParameterSlider("泪眼形变", key: "wateryEyeShape", range: 0...2, fallback: 1.1)
                }
            }
        }
    }

    private var sceneControls: some View {
        Group {
            NativeSection(title: "天气") {
                NativeChipGrid(items: weatherOptions, selected: petState.sceneString("weather", fallback: "sunny")) {
                    petState.updateScene("weather", value: $0)
                }
                SceneToggle("雷暴", key: "thunder")
                SceneGroupSlider("雨量", group: "weatherAmounts", key: "rain", range: 0...2, fallback: 1)
                SceneGroupSlider("云量", group: "weatherAmounts", key: "cloud", range: 0...2, fallback: 1)
                SceneGroupSlider("鱼雨数量", group: "weatherAmounts", key: "fish", range: 0...2, fallback: 1)
            }
            NativeSection(title: "地毯与灯光") {
                SceneToggle("显示地毯", key: "rugEnabled", fallback: true)
                NativeChipGrid(items: rugShapeOptions, selected: petState.sceneString("rugShape", fallback: "random")) {
                    petState.updateScene("rugShape", value: $0)
                }
                SceneGroupSlider("灯光方位", group: "light", key: "azimuth", range: -150...150, fallback: 53)
                SceneGroupSlider("灯光高度", group: "light", key: "elevation", range: 8...82, fallback: 46)
            }
            NativeSection(title: "木地板") {
                SceneColorRow("底色", group: "floor", key: "baseColor", fallback: "#d9b77f")
                SceneColorRow("缝隙", group: "floor", key: "seamColor", fallback: "#7d5b3e")
                SceneColorRow("木纹", group: "floor", key: "grainColor", fallback: "#9f744d")
                SceneGroupSlider("板宽", group: "floor", key: "plankWidth", range: 0.35...1.6, fallback: 0.82)
                SceneGroupSlider("木纹密度", group: "floor", key: "grainDensity", range: 0...1.5, fallback: 0.72)
                SceneGroupSlider("方向", group: "floor", key: "direction", range: 0...180, fallback: 8)
            }
            NativeSection(title: "排线与阴影") {
                SceneGroupSlider("排线频率", group: "hatch", key: "frequency", range: 8...80, fallback: 32)
                SceneGroupSlider("线宽", group: "hatch", key: "width", range: 0.02...0.48, fallback: 0.12)
                SceneGroupSlider("抖动", group: "hatch", key: "jitter", range: 0...1, fallback: 0.2)
                SceneGroupSlider("暗面强度", group: "hatch", key: "shadeAlpha", range: 0...1, fallback: 0.45)
                SceneGroupSlider("身体排线", group: "hatch", key: "bodyHatch", range: 0...1, fallback: 0.35)
            }
        }
    }

    private func ParameterSlider(_ title: String, key: String, range: ClosedRange<Double>, fallback: Double) -> some View {
        NativeSlider(title: title, value: Binding(
            get: { petState.double(key, fallback: fallback, catIndex: selectedCat) },
            set: { petState.updateParameter(key, value: $0, catIndex: selectedCat) }
        ), range: range)
    }

    private func ParameterToggle(_ title: String, key: String, fallback: Bool = false) -> some View {
        Toggle(title, isOn: Binding(
            get: { petState.bool(key, fallback: fallback, catIndex: selectedCat) },
            set: { petState.updateParameter(key, value: $0, catIndex: selectedCat) }
        )).frame(minHeight: 44)
    }

    private func NativeColorRow(_ title: String, key: String, fallback: String) -> some View {
        EditorColorRow(title: title, hex: Binding(
            get: { petState.string(key, fallback: fallback, catIndex: selectedCat) },
            set: { petState.updateParameter(key, value: $0, catIndex: selectedCat) }
        ))
    }

    private func SceneToggle(_ title: String, key: String, fallback: Bool = false) -> some View {
        Toggle(title, isOn: Binding(
            get: { petState.sceneBool(key, fallback: fallback) },
            set: { petState.updateScene(key, value: $0) }
        )).frame(minHeight: 44)
    }

    private func SceneGroupSlider(_ title: String, group: String, key: String, range: ClosedRange<Double>, fallback: Double) -> some View {
        NativeSlider(title: title, value: Binding(
            get: { petState.sceneDouble([group, key], fallback: fallback) },
            set: { petState.updateSceneGroup(group, key: key, value: $0) }
        ), range: range)
    }

    private func SceneColorRow(_ title: String, group: String, key: String, fallback: String) -> some View {
        EditorColorRow(title: title, hex: Binding(
            get: {
                ((petState.scene[group] as? [String: Any])?[key] as? String) ?? fallback
            },
            set: { petState.updateSceneGroup(group, key: key, value: $0) }
        ))
    }
}

private enum EditorTab: String, CaseIterable, Identifiable {
    case shape, coat, face
    var id: String { rawValue }
    var title: String { switch self { case .shape: "体型"; case .coat: "花色"; case .face: "脸部" } }
}

private enum EditorScope: String, CaseIterable, Identifiable {
    case cats, scene
    var id: String { rawValue }
    var title: String { self == .cats ? "猫咪" : "场景" }
    var icon: String { self == .cats ? "pawprint.fill" : "mountain.2.fill" }
}

private let coatOptions = [("orange", "大橘"), ("greyTabby", "灰狸花"), ("brownTabby", "棕狸花"), ("cream", "奶油"), ("tuxedo", "奶牛"), ("calico", "三花"), ("tortoiseshell", "玳瑁"), ("siamese", "暹罗"), ("black", "黑猫"), ("white", "白猫"), ("blueGrey", "蓝灰")]
private let editorPoseOptions = [("standing", "站立"), ("loaf", "面包"), ("stretch", "伸懒腰"), ("biped", "双足"), ("slouchSit", "坐下"), ("humanSit", "瘫坐"), ("sideFlat", "侧卧"), ("banana", "香蕉")]
private let weatherOptions = [("sunny", "晴天"), ("cloudy", "阴天"), ("fishRain", "鱼雨")]
private let rugShapeOptions = [("random", "随机"), ("square", "方形"), ("circle", "圆形"), ("diamond", "菱形")]

private struct NativeSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 18))
    }
}

private struct NativeSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var body: some View {
        VStack(spacing: 4) {
            HStack { Text(title); Spacer(); Text(value.formatted(.number.precision(.fractionLength(2)))).monospacedDigit().foregroundStyle(.secondary) }
            Slider(value: $value, in: range).accessibilityLabel(title)
        }.frame(minHeight: 52)
    }
}

private struct NativeChipGrid: View {
    let items: [(String, String)]
    let selected: String
    let onSelect: (String) -> Void
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], spacing: 8) {
            ForEach(items, id: \.0) { item in
                Button(item.1) { onSelect(item.0) }
                    .buttonStyle(.bordered)
                    .tint(selected == item.0 ? .orange : .secondary)
                    .frame(minHeight: 44)
            }
        }
    }
}

private struct EditorColorRow: View {
    let title: String
    @Binding var hex: String
    var body: some View {
        ColorPicker(title, selection: Binding(
            get: { Color(hex: hex) },
            set: { hex = $0.hexString ?? hex }
        ), supportsOpacity: false).frame(minHeight: 44)
    }
}

private extension Color {
    static let meowPaper = Color(red: 0.94, green: 0.95, blue: 0.84)
    static let meowCanvas = Color(red: 0.94, green: 0.91, blue: 0.82)
    init(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let value = UInt64(clean, radix: 16) ?? 0xE6913F
        self.init(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
    var hexString: String? {
        let color = UIColor(self)
        guard let components = color.cgColor.components, components.count >= 3 else { return nil }
        return String(format: "#%02X%02X%02X", Int(components[0] * 255), Int(components[1] * 255), Int(components[2] * 255))
    }
}
