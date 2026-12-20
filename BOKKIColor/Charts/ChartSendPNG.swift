import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Descriptive information for the generic PNG attachment. It grants no permission
/// and is not an acknowledgement from a receiving application.
struct ChartSendPNG: Codable, Equatable {
    var schemaVersion = 1
    let requestID: UUID
    let destination: String
    let chartID: String
    let layout: String
    let source: String
    let purpose: String
    var colorSpace = "sRGB"
    var appliedToPixels = false

    func attaching(to png: Data) throws -> Data {
        let description = String(decoding: try JSONEncoder().encode(self), as: UTF8.self)
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.png.identifier else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let properties = [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGDescription: description]] as CFDictionary
        CGImageDestinationAddImageFromSource(destination, source, 0, properties)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return output as Data
    }

    static func read(from png: Data) throws -> Self {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.png.identifier,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let pngProperties = properties[kCGImagePropertyPNGDictionary as String] as? [String: Any],
              let description = pngProperties[kCGImagePropertyPNGDescription as String] as? String else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return try JSONDecoder().decode(Self.self, from: Data(description.utf8))
    }
}
