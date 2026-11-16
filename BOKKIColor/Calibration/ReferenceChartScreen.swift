import SwiftUI

/// Full-screen chart for BOKKI Filter's reference shot, with no BOKKI CAM link: the same corner markers and 24 ColorChecker
/// patches the linked calibration draws for `cc24_after2014`, through the same drawing code, and nothing on top of them.
/// Tap anywhere to close.
struct ReferenceChartScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State private var lock = DisplayLock()

    var body: some View {
        GeometryReader { geo in Self.content(size: geo.size) }
            .ignoresSafeArea()
            .statusBarHidden()
            .persistentSystemOverlays(.hidden)
            .contentShape(Rectangle())
            .onTapGesture { dismiss() }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(tr("닫기"))
            .accessibilityIdentifier("referenceChartScreen")
            .onAppear { lock.start(lockBrightness: true) }
            .onDisappear { lock.stop() }
    }

    /// The picture for a screen of this size: black, then the frame the link would have been sent for that orientation.
    @ViewBuilder
    static func content(size: CGSize) -> some View {
        ZStack {
            Color.black
            if let frame = CalibrationFrame.reference(landscape: size.width > size.height) {
                CalibrationScreen.target(frame, size: size)
            }
        }
    }
}
