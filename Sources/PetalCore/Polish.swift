import Foundation
import Intents

public enum Season: String, CaseIterable {
    case spring, summer, autumn, winter

    public static func current(_ date: Date = Date(), southernHemisphere: Bool = false) -> Season {
        let month = Calendar.current.component(.month, from: date)
        let northern: Season
        switch month {
        case 3...5: northern = .spring
        case 6...8: northern = .summer
        case 9...11: northern = .autumn
        default: northern = .winter
        }
        guard southernHemisphere else { return northern }
        switch northern {
        case .spring: return .autumn
        case .summer: return .winter
        case .autumn: return .spring
        case .winter: return .summer
        }
    }
}

public enum Chime {
    public static let sampleRate = 44_100

    public static func samples(duration: Double = 0.42) -> [Float] {
        let count = Int(duration * Double(sampleRate))
        var out = [Float](repeating: 0, count: count)
        func drop(start: Double, low: Double, high: Double, length: Double, gain: Float) {
            let from = Int(start * Double(sampleRate))
            let n = Int(length * Double(sampleRate))
            var phase = 0.0
            for i in 0..<n where from + i < count {
                let t = Double(i) / Double(n)
                let freq = low * pow(high / low, min(t * 3, 1))
                phase += 2 * Double.pi * freq / Double(sampleRate)
                let attack = Float(min(Double(i) / 120, 1))
                let envelope = Float(exp(-6 * t))
                out[from + i] += Float(sin(phase)) * envelope * attack * gain
            }
        }
        drop(start: 0, low: 520, high: 1250, length: 0.22, gain: 0.55)
        drop(start: 0.13, low: 700, high: 1500, length: 0.26, gain: 0.28)
        let fade = Int(0.02 * Double(sampleRate))
        for i in 0..<fade { out[count - 1 - i] *= Float(i) / Float(fade) }
        return out
    }

    public static func wav() -> Data {
        let pcm = samples().map { Int16(max(-1, min(1, $0)) * 30_000) }
        var data = Data()
        func append<T: FixedWidthInteger>(_ v: T) { var le = v.littleEndian; withUnsafeBytes(of: &le) { data.append(contentsOf: $0) } }
        let byteCount = UInt32(pcm.count * 2)
        data.append("RIFF".data(using: .ascii)!); append(UInt32(36) + byteCount)
        data.append("WAVE".data(using: .ascii)!)
        data.append("fmt ".data(using: .ascii)!); append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(UInt32(sampleRate)); append(UInt32(sampleRate * 2)); append(UInt16(2)); append(UInt16(16))
        data.append("data".data(using: .ascii)!); append(byteCount)
        for s in pcm { append(s) }
        return data
    }
}

public struct QuietPolicy: Codable, Equatable {
    public var quietDuringFocus = true
    public var quietHoursEnabled = false
    public var quietFromHour = 22
    public var quietToHour = 7
    public init() {}

    public func isQuiet(focused: Bool, at date: Date = Date()) -> Bool {
        if quietDuringFocus && focused { return true }
        guard quietHoursEnabled else { return false }
        let hour = Calendar.current.component(.hour, from: date)
        if quietFromHour == quietToHour { return false }
        return quietFromHour < quietToHour ? (quietFromHour..<quietToHour).contains(hour) : (hour >= quietFromHour || hour < quietToHour)
    }
}

public enum FocusMonitor {
    static var canAsk: Bool {
        Bundle.main.object(forInfoDictionaryKey: "NSFocusStatusUsageDescription") != nil
    }

    public static func requestAccess() async {
        guard canAsk else { return }
        _ = await INFocusStatusCenter.default.requestAuthorization()
    }

    public static var isFocused: Bool {
        guard canAsk, INFocusStatusCenter.default.authorizationStatus == .authorized else { return false }
        return INFocusStatusCenter.default.focusStatus.isFocused ?? false
    }
}
