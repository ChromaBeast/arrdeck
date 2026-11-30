import SwiftUI

/// Written by the Flutter app (lib/data/surfaces.dart) through the App Group.
let appGroup = "group.com.chromabeast.arrdeck"
let shared = UserDefaults(suiteName: appGroup)

enum Palette {
    static let surface = Color(red: 0x1F / 255, green: 0x20 / 255, blue: 0x23 / 255)
    static let line = Color(red: 0x30 / 255, green: 0x31 / 255, blue: 0x35 / 255)
    static let text = Color(red: 0xEC / 255, green: 0xEC / 255, blue: 0xEE / 255)
    static let secondary = Color(red: 0xA3 / 255, green: 0xA4 / 255, blue: 0xAA / 255)
    static let meta = Color(red: 0x7D / 255, green: 0x7E / 255, blue: 0x85 / 255)
    static let accent = Color(red: 0x5B / 255, green: 0x8D / 255, blue: 0xEF / 255)
    static let error = Color(red: 0xE5 / 255, green: 0x64 / 255, blue: 0x5B / 255)
}

/// Thin progress bar matching the app's `Bar2`.
struct Bar: View {
    let value: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.line)
                Capsule().fill(Palette.accent)
                    .frame(width: g.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: 3)
    }
}
