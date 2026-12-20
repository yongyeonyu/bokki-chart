import Foundation
import ImageIO
import CoreImage
import UniformTypeIdentifiers

// One image per process. The local broker provides bytes and controls all filesystem writes.
struct Job: Decodable {
    var action: String
    var look: String?
    var level: Int?
    var adaptive: Bool?
    var sensor: String?
    var camera: String?
    var profile: String?
}
enum Failure: Error { case input, unsupported, render, unknownLook, invalidOptions }
let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let ctx = CIContext(options: [.cacheIntermediates:false])
let space = CGColorSpace(name: CGColorSpace.displayP3)!
func output(_ object: Any) throws {
    FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: object))
}
func run() throws {
    let j = try JSONDecoder().decode(Job.self, from: Data(CommandLine.arguments[1].utf8))
    let level = j.level ?? 8
    guard (0...10).contains(level) else { throw Failure.invalidOptions }
    var city = j.look ?? "Seoul"
    let auto = city == "auto"
    var photo: CGImage?
    var capture: String?
    var brightness = 0.0
    if ["inspect","filter","preview"].contains(j.action) {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        guard let src = CGImageSourceCreateWithData(data as CFData,nil),
              CGImageSourceGetCount(src) == 1,
              let props = CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, w <= 16384, h <= 16384, w*h <= 65000000 else { throw Failure.input }
        capture = (props[kCGImagePropertyExifDictionary] as? [CFString:Any])?[kCGImagePropertyExifDateTimeOriginal] as? String
        let size = j.action == "inspect" ? 160 : (j.action == "preview" ? 960 : max(w,h))
        let opts: [CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
          kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:size]
        guard let img = CGImageSourceCreateThumbnailAtIndex(src,0,opts as CFDictionary),
              img.colorSpace?.isHDR() != true, img.contentHeadroom <= 1,
              CGImageSourceCopyAuxiliaryDataInfoAtIndex(src,0,kCGImageAuxiliaryDataTypeHDRGainMap) == nil,
              CGImageSourceCopyAuxiliaryDataInfoAtIndex(src,0,kCGImageAuxiliaryDataTypeISOGainMap) == nil
        else { throw Failure.unsupported }
        let bounds = CGRect(x:0,y:0,width:img.width,height:img.height)
        guard let buffer = CGContext(data:nil,width:img.width,height:img.height,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Failure.render }
        buffer.draw(img,in:bounds)
        photo = buffer.makeImage()
        var pixel = [UInt8](repeating:0,count:4)
        let avg = CIImage(cgImage:img).applyingFilter("CIAreaAverage",parameters:[kCIInputExtentKey:CIVector(cgRect:bounds)])
        ctx.render(avg,toBitmap:&pixel,rowBytes:4,bounds:CGRect(x:0,y:0,width:1,height:1),format:.RGBA8,colorSpace:space)
        let r = Double(pixel[0]), g = Double(pixel[1]), b = Double(pixel[2])
        brightness = (0.2126*r + 0.7152*g + 0.0722*b)/255
        if auto {
            city = brightness < 0.28 ? "Tokyo" : brightness > 0.82 ? "Otaru" :
                   r-b > 40 ? "Jeonju" : r-b > 18 ? "Rome" : "Seoul"
        }
        if j.action == "inspect" {
            try output(["look":city,"brightness":brightness,"width":w,"height":h,"capture":capture ?? ""] as [String:Any])
            return
        }
    }
    guard let look = CityLook.library.first(where: { $0.name.lowercased() == city.lowercased() || $0.id == city }) else { throw Failure.unknownLook }
    let adaptive = j.adaptive ?? (level > 0 && CityLook.adaptiveIDs.contains(look.id) && j.sensor == nil && j.profile != "M")
    guard !adaptive || (CityLook.adaptiveIDs.contains(look.id) && j.sensor == nil && level > 0 && j.profile != "M") else { throw Failure.invalidOptions }
    if j.action == "qr" {
        guard let cam = Osmo(rawValue:j.camera ?? "P3"), ["M","N"].contains(j.profile ?? "N"),
              let shot = LookHandoff(.init(camera:cam,log:j.profile == "M",city:look.id,level:level),adaptive:adaptive),
              let qr = shot.qrImage() else { throw Failure.invalidOptions }
        let code = CIImage(cgImage:qr).transformed(by:CGAffineTransform(scaleX:10,y:10))
        let image = code.composited(over:CIImage(color:.white)).cropped(to:code.extent.insetBy(dx:-50,dy:-50))
        let png = try ctx.pngRepresentation(of:image,format:.RGBA8,colorSpace:space)
        guard let png else { throw Failure.render }
        try output(["payload":shot.id,"png":png.base64EncodedString()])
        return
    }
    guard let photo else { throw Failure.input }
    let file = j.sensor == nil ? "LookPreview.plist" : "LookSensorPreview.plist"
    let tables = try PropertyListDecoder().decode([String:Data].self,from:Data(contentsOf:root.appendingPathComponent(file)))
    let key = look.id + (j.sensor.map { "@" + $0 } ?? "")
    guard let table = tables[key], let image = ChartPhotoPipeline(resources:root).render(photo,table:table,level:level,city:look.id,adaptive:adaptive) else { throw Failure.render }
    let out = NSMutableData()
    guard let dst = CGImageDestinationCreateWithData(out,UTType.jpeg.identifier as CFString,1,nil) else { throw Failure.render }
    var props: [CFString:Any] = [kCGImageDestinationLossyCompressionQuality:0.96,kCGImagePropertyOrientation:1]
    if let capture { props[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifDateTimeOriginal:capture] }
    CGImageDestinationAddImage(dst,image,props as CFDictionary)
    guard CGImageDestinationFinalize(dst) else { throw Failure.render }
    FileHandle.standardOutput.write(out as Data)
}
do { try run() } catch { FileHandle.standardError.write(Data("\(error)".utf8)); exit(1) }
