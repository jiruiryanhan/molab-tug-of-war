import SwiftUI

/// The two team colours, from the system palette so they keep their contrast in light and
/// dark mode and match the rest of iOS.
enum Palette {
    static let red = Color.red
    static let blue = Color.blue

    static func color(_ team: Team) -> Color {
        team == .red ? red : blue
    }
}
