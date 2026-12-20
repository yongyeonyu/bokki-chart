import Foundation
import CoreImage
import BOKKIBYOA

// Synthetic recipes only. The worker test supplies a freshly issued fixture grant.
let verify = CommandLine.arguments.last == "verify"
for camera in Osmo.allCases {
    for log in [false, true] {
        let recipe = LookRecipe(camera: camera, log: log, city: "shotguide-summer_platform", level: 8)
        let offer = ChartOffer(recipe)
        let saved = try JSONDecoder().decode(ChartOffer.self, from: JSONEncoder().encode(offer))
        precondition(saved.isCurrent(offer.proposal, active: true, latest: offer, current: recipe))
        precondition(!saved.isCurrent(offer.proposal, active: false, latest: offer, current: recipe))
        precondition(!saved.isCurrent(offer.proposal, active: true, latest: ChartOffer(recipe), current: recipe))
        precondition(!saved.permits(offer.proposal, current: recipe, approved: false))
        let changed = LookRecipe(camera: camera, log: !log, city: recipe.city, level: recipe.level)
        precondition(!saved.permits(offer.proposal, current: changed, approved: true))
        let look = LookHandoff(recipe)!
        let url = URL(fileURLWithPath: "\(camera.rawValue)-\(log).png")
        if verify {
            let bytes = try Data(contentsOf: url)
            let returned = try Data(contentsOf: url.appendingPathExtension("returned"))
            precondition(bytes == returned)
            let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])!
            let codes = detector.features(in: CIImage(data: returned)!).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
            precondition(codes == [look.id])
            print("PASS", url.lastPathComponent, bytes.count, "bytes, QR and consent checks")
        } else {
            try ChartDelivery.png(look.qrImage()!).write(to: url)
        }
    }
}
