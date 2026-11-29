import SwiftUI

enum Theme {
    static let background = Color(red: 0.027, green: 0.027, blue: 0.055)
    static let card = Color(red: 0.075, green: 0.075, blue: 0.21)
    static let violet = Color(red: 0.45, green: 0.43, blue: 1.0)
    static let amber = Color(red: 1.0, green: 0.74, blue: 0.33)
    static let secondary = Color.white.opacity(0.55)
    static let tertiary = Color.white.opacity(0.3)
}

extension Text {
    /// Small spaced-out capitals used for labels.
    func caption(_ color: Color = Theme.secondary) -> some View {
        self.font(.system(size: 9.5, weight: .medium))
            .tracking(1.4)
            .textCase(.uppercase)
            .foregroundStyle(color)
    }
}
