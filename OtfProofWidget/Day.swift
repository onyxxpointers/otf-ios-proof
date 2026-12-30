import Foundation
import SwiftUI
import UIKit

enum AreaKey {
    static func of(_ pillar: String) -> String {
        ["Finance": "fin", "Social": "soc", "Physical": "phy", "Mental": "men"][pillar] ?? "none"
    }
}

/// The page's colours (styles/tokens.css), light and dark.
enum Theme {
    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        func ui(_ v: UInt32) -> UIColor {
            UIColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        }
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? ui(dark) : ui(light) })
    }
    static let background = pair(0xf1f4fb, 0x0a1024)
    static let raised = pair(0xe8edf8, 0x1a2444)
    static let text = pair(0x0b1431, 0xf5f7ff)
    static let quiet = pair(0x36405f, 0xc2cbe8)
    static let water = pair(0x05599a, 0x5fd0ff)

    static func area(_ key: String) -> Color {
        switch key {
        case "fin": return pair(0x10b981, 0x2ed398)
        case "soc": return pair(0xec4899, 0xff6aae)
        case "phy": return pair(0xf57416, 0xff9438)
        case "men": return pair(0x7c5cf5, 0x9d86ff)
        default: return pair(0x0a8fe0, 0x3dbbff)
        }
    }
}

/// Today as the page last showed it.
struct DaySummary: Codable, Equatable {
    struct Area: Codable, Equatable {
        var k: String
        var d: Int
        var t: Int
    }
    struct Thing: Codable, Equatable {
        var title: String
        var k: String
        var h: String
    }
    var date: String
    var done: Int
    var total: Int
    var areas: [Area]
    var next: [Thing]

    static func dayKey(_ now: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    init?(message: [String: Any]) {
        var all = message
        all["date"] = DaySummary.dayKey()
        all["cmd"] = nil
        guard let data = try? JSONSerialization.data(withJSONObject: all),
              let day = try? JSONDecoder().decode(DaySummary.self, from: data) else { return nil }
        self = day
    }

    /// Nothing from another day is shown as today's.
    static func load(at now: Date = Date()) -> DaySummary? {
        guard let data = SharedStore.suite?.data(forKey: "day"),
              let day = try? JSONDecoder().decode(DaySummary.self, from: data), day.date == dayKey(now) else { return nil }
        return day
    }

    /// False if nothing changed.
    @discardableResult
    func save() -> Bool {
        guard DaySummary.load() != self, let data = try? JSONEncoder().encode(self) else { return false }
        SharedStore.suite?.set(data, forKey: "day")
        return true
    }

    static func tick(_ title: String) -> Bool {
        guard var day = load(), let at = day.next.firstIndex(where: { $0.title == title }) else { return false }
        let thing = day.next.remove(at: at)
        day.done = min(day.total, day.done + 1)
        if let a = day.areas.firstIndex(where: { $0.k == thing.k }) { day.areas[a].d = min(day.areas[a].t, day.areas[a].d + 1) }
        day.save()
        return true
    }
}
