import SwiftUI
import UIKit

/// UI tokens for the app's own chrome (lists, editor cards, thumbnails). Measured chart colours never use these.
/// Mood from DESIGN.md (neutral ink, 4 pt grid, hairlines instead of drop shadows); Apple HIG and system
/// materials, text styles and Dynamic Type stay as they are.
enum ChartDesign {
    /// 4 pt grid.
    enum Space {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let sm: CGFloat = 12
        static let md: CGFloat = 16
        static let lg: CGFloat = 24
        static let xl: CGFloat = 32
    }

    enum Radius {
        /// Inputs, small fields.
        static let sm: CGFloat = 6
        /// Swatches and thumbnails.
        static let md: CGFloat = 8
        /// Cards.
        static let lg: CGFloat = 12
        /// Large before/after swatch.
        static let xl: CGFloat = 16
    }

    /// 1 pt divider that keeps an edge crisp in light and dark without a coloured cast.
    static let hairline = Color.primary.opacity(0.12)
    static let hairlineStrong = Color.primary.opacity(0.24)
}

extension View {
    /// Card surface: system background, continuous corners and a hairline edge, no drop shadow.
    func chartCard(radius: CGFloat = ChartDesign.Radius.lg) -> some View {
        background(.background, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(ChartDesign.hairline, lineWidth: 1))
    }

    /// Prominent button whose label stays readable on the ink accent (light: ink fill, white label; dark: light
    /// fill, dark label). `onBlack` is for the always-black calibration screens: white fill, black label.
    func chartProminentButton(onBlack: Bool = false) -> some View {
        buttonStyle(.borderedProminent)
            .tint(onBlack ? Color.white : Color.accentColor)
            .foregroundStyle(onBlack ? Color.black : Color(uiColor: .systemBackground))
    }

    /// Clips to continuous corners and draws a hairline edge (swatches, thumbnails).
    func chartHairlineShape(radius: CGFloat, strong: Bool = false) -> some View {
        clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(strong ? ChartDesign.hairlineStrong : ChartDesign.hairline, lineWidth: 1))
    }
}
