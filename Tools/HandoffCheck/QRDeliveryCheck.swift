// Compile with the pinned macOS BOKKIBYOA module and Chart's LookHandoff.swift.
// Place Chart's bundled LookPalette.json next to the executable. No account or network.
import BOKKIBYOA
import CoreImage
import Foundation

@main
enum QRDeliveryCheck {
    static func main() throws {
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])!
        for camera in Osmo.allCases {
            for log in [true, false] {
                let recipe = LookRecipe(camera: camera, log: log, city: "shotguide-golden_years_film", level: 8)
                guard let shot = LookHandoff(recipe), let qr = shot.qrImage() else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                let png = try ChartDelivery.png(qr)
                guard let image = CIImage(data: png), png.count <= 524288,
                      image.extent.width <= 1280,
                      let decoded = detector.features(in: image).first as? CIQRCodeFeature,
                      decoded.messageString == shot.id else { throw CocoaError(.fileReadCorruptFile) }
                print(camera.rawValue, log ? "D-Log M" : "Normal", "PNG bytes", png.count, "PASS")
            }
        }
    }
}
