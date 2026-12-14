import SwiftUI
import AppKit
import PetalCore

enum Prefs {
    static let defaults = UserDefaults.standard

    static func bool(_ key: String, default value: Bool) -> Bool {
        defaults.object(forKey: key) as? Bool ?? value
    }

    static var soundsOn: Bool { bool("soundsOn", default: false) }
    static var notchOn: Bool { bool("notchOn", default: true) }
    static var privateNotch: Bool { bool("privateNotch", default: true) }
    static var southern: Bool { bool("southern", default: false) }
    static var occasionsOn: Bool { bool("occasionsOn", default: false) }
    static var textSizeIndex: Int { defaults.object(forKey: "textSize") as? Int ?? 1 }
    static var iconStyle: IconStyle { IconStyle(rawValue: defaults.string(forKey: "iconStyle") ?? "") ?? .standard }

    static var quiet: QuietPolicy {
        var policy = QuietPolicy()
        policy.quietDuringFocus = bool("quietFocus", default: false)
        policy.quietHoursEnabled = bool("quietHoursOn", default: false)
        policy.quietFromHour = defaults.object(forKey: "quietFrom") as? Int ?? 22
        policy.quietToHour = defaults.object(forKey: "quietTo") as? Int ?? 7
        return policy
    }

    static let textSizes: [DynamicTypeSize] = [.small, .large, .xxLarge, .xxxLarge]
    static var dynamicType: DynamicTypeSize { textSizes[max(0, min(textSizeIndex, textSizes.count - 1))] }
}

struct SettingsView: View {
    @AppStorage("textSize") private var textSize = 1
    @AppStorage("iconStyle") private var iconStyle = IconStyle.standard.rawValue
    @AppStorage("soundsOn") private var soundsOn = false
    @AppStorage("notchOn") private var notchOn = true
    @AppStorage("privateNotch") private var privateNotch = true
    @AppStorage("quietFocus") private var quietFocus = false
    @AppStorage("occasionsOn") private var occasionsOn = false
    @AppStorage("quietHoursOn") private var quietHoursOn = false
    @AppStorage("quietFrom") private var quietFrom = 22
    @AppStorage("quietTo") private var quietTo = 7
    @AppStorage("southern") private var southern = false

    var body: some View {
        Form {
            SwiftUI.Section("Appearance") {
                Picker("Text size", selection: $textSize) {
                    Text("Small").tag(0)
                    Text("Default").tag(1)
                    Text("Large").tag(2)
                    Text("Extra large").tag(3)
                }
                Picker("App icon", selection: $iconStyle) {
                    ForEach(IconStyle.allCases, id: \.rawValue) { style in Text(LocalizedStringKey(style.title)).tag(style.rawValue) }
                }
                .onChange(of: iconStyle) { applyIconStyle() }
                Toggle("Southern hemisphere seasons", isOn: $southern)
            }
            SwiftUI.Section("Photos") {
                Toggle("Name photos after Calendar and Contacts events", isOn: $occasionsOn)
                    .onChange(of: occasionsOn) {
                        if occasionsOn {
                            Occasions.provider = SystemOccasions()
                            Task { await SystemOccasions.requestAccess() }
                        } else {
                            Occasions.provider = nil
                        }
                    }
            }
            SwiftUI.Section("When files are sorted") {
                Toggle("Show a note at the notch", isOn: $notchOn)
                Toggle("Hide file names from screen recordings", isOn: $privateNotch).disabled(!notchOn)
                Toggle("Soft water-drop sound", isOn: $soundsOn)
                Toggle("Stay quiet during Focus", isOn: $quietFocus)
                    .onChange(of: quietFocus) { if quietFocus { Task { await FocusMonitor.requestAccess() } } }
                Toggle("Quiet hours", isOn: $quietHoursOn)
                if quietHoursOn {
                    HStack {
                        Picker("From", selection: $quietFrom) { ForEach(0..<24, id: \.self) { Text(hourLabel($0)).tag($0) } }
                        Picker("To", selection: $quietTo) { ForEach(0..<24, id: \.self) { Text(hourLabel($0)).tag($0) } }
                    }
                }
                Text("Focus detection asks for permission the first time. System notifications always follow your Focus settings.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .padding(.vertical, 8)
    }

    func hourLabel(_ hour: Int) -> String {
        let date = Calendar.current.date(from: DateComponents(hour: hour)) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}
