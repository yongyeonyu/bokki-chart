import CoreGraphics
import CoreImage
import ImageIO
import Foundation

@main
enum OC06ImageCheck {
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static let context = CIContext(options: [.workingColorSpace: space, .outputColorSpace: space])

    static func render(_ image: CIImage) -> CGImage {
        context.createCGImage(image, from: image.extent.integral)!
    }

    static func load(_ url: URL) -> CGImage {
        CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(url as CFURL,nil)!,0,nil)!
    }

    static func save(_ image: CGImage, _ url: URL) {
        let writer = CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!
        CGImageDestinationAddImage(writer,image,nil)
        precondition(CGImageDestinationFinalize(writer))
    }

    static func resize(_ image: CGImage, to width: Int) -> CGImage {
        let scale = Double(width)/Double(image.width)
        return render(CIImage(cgImage: image).transformed(by: CGAffineTransform(scaleX: scale,y: scale)))
    }

    static func modify(_ image: CGImage, _ pixel: (Int,Int,Double,Double,Double)->SIMD3<Double>) -> CGImage {
        let w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0,count: 4*w*h)
        return bytes.withUnsafeMutableBytes { pointer in
            let graphics = CGContext(data:pointer.baseAddress,width:w,height:h,bitsPerComponent:8,
                                     bytesPerRow:4*w,space:space,
                                     bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            graphics.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
            for y in 0..<h {
                for x in 0..<w {
                    let i = (y*w+x)*4
                    let rgb = pixel(x,y,Double(pointer[i])/255,Double(pointer[i+1])/255,Double(pointer[i+2])/255)
                    for channel in 0..<3 { pointer[i+channel] = UInt8((min(1,max(0,rgb[channel]))*255).rounded()) }
                }
            }
            return graphics.makeImage()!
        }
    }

    static func syntheticGrid() -> CGImage {
        let graphics = CGContext(data:nil,width:1000,height:660,bitsPerComponent:8,bytesPerRow:4000,space:space,
                                 bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        graphics.setFillColor(gray:0,alpha:1)
        graphics.fill(CGRect(x:0,y:0,width:1000,height:660))
        for row in 0..<4 {
            for column in 0..<6 {
                let color = OC06Calibration.targets[row*6+column]
                graphics.setFillColor(red:color.x,green:color.y,blue:color.z,alpha:1)
                graphics.fill(CGRect(x:30+column*158,y:30+row*150,width:144,height:136))
            }
        }
        return graphics.makeImage()!
    }

    static func main() throws {
        let arguments = CommandLine.arguments
        let input = URL(fileURLWithPath: arguments[1]), output = URL(fileURLWithPath: arguments[2],isDirectory:true)
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        let clean = resize(load(input),to:1120), ci = CIImage(cgImage:clean)
        let rotate90 = render(ci.oriented(.right))
        let rotate180 = render(ci.oriented(.down))
        let filter = CIFilter(name:"CIPerspectiveTransform")!
        filter.setValue(ci,forKey:kCIInputImageKey)
        for (key,point) in [
            ("inputTopLeft",CIVector(x:140,y:645)),("inputTopRight",CIVector(x:1210,y:720)),
            ("inputBottomRight",CIVector(x:1030,y:48)),("inputBottomLeft",CIVector(x:30,y:0))
        ] { filter.setValue(point,forKey:key) }
        let perspective = render(filter.outputImage!)
        let tinted = modify(clean) { _,_,r,g,b in SIMD3(0.90*r,0.78*g,0.82*b) }
        let channelMix = modify(clean) { _,_,r,g,b in
            SIMD3(0.78*r+0.07*g,0.05*r+0.82*g,0.03*g+0.84*b)
        }
        let dim = modify(clean) { _,_,r,g,b in SIMD3(r*0.70,g*0.70,b*0.70) }
        let exposure = modify(clean) { _,_,r,g,b in SIMD3(r*1.34,g*1.34,b*1.34) }
        let brightness = modify(clean) { _,_,r,g,b in SIMD3(r*0.8+0.23,g*0.8+0.23,b*0.8+0.23) }
        let localGlare = modify(clean) { x,y,r,g,b in
            let distance = hypot(Double(x)-215,Double(y)-430)
            let reflection = max(0,1-distance/75)*0.95
            return SIMD3(r,g,b)*(1-reflection) + SIMD3(repeating:reflection)
        }
        let frame = CGRect(x:0,y:0,width:1920,height:1200)
        let background = CIImage(color:.black).cropped(to: frame)
        let smallChart = CIImage(cgImage:resize(clean,to:900))
            .transformed(by:CGAffineTransform(translationX:8,y:347))
        let offCenter = render(smallChart.composited(over:background))
        let bands = modify(clean) { _,y,r,g,b in
            let gain = (y/5)%2 == 0 ? 0.91 : 0.69
            return SIMD3(r,g,b)*gain
        }
        let blur = render(ci.clampedToExtent().applyingGaussianBlur(sigma:2.5).cropped(to:ci.extent))
        let blurSevere = render(ci.clampedToExtent().applyingGaussianBlur(sigma:4).cropped(to:ci.extent))
        let mirror = render(ci.oriented(.upMirrored))
        let photo = modify(clean) { x,y,r,g,b in
            let xn = Double(x)/Double(clean.width), yn = Double(y)/Double(clean.height)
            // Photographic palettes have no measurement markers. Keep just the
            // center icon geometry while removing the entire header/footer strip.
            if yn < 0.1 || yn > 0.9 { return .zero }
            return SIMD3(r*0.8+0.12*xn,g*0.5,b*0.45)
        }
        let qrGenerator = CIFilter(name:"CIQRCodeGenerator")!
        qrGenerator.setValue(Data("bokki://look/example".utf8),forKey:"inputMessage")
        let qr = render(qrGenerator.outputImage!.transformed(by:CGAffineTransform(scaleX:18,y:18)))
        let centralOnly = clean.cropping(to:CGRect(x:450,y:205,width:220,height:220))!
        let cases: [(String,CGImage,OC06Guidance)] = [
            ("reference",clean,.ready),("rotate90",rotate90,.ready),("rotate180",rotate180,.ready),
            ("perspective",perspective,.ready),("tinted",tinted,.ready),("channelMix",channelMix,.ready),
            ("dim",dim,.ready),("exposure",exposure,.reduceExposure),("glare",brightness,.reduceGlare),
            ("localGlare",localGlare,.reduceGlare),("offCenter",offCenter,.align),("bands",bands,.adjustShutter),("blur",blur,.refocus),("blurSevere",blurSevere,.notDetected),
            ("small",resize(clean,to:350),.moveCloser),("mirror",mirror,.notDetected),
            ("classicGrid",syntheticGrid(),.notDetected),("photo",photo,.notDetected),("qr",qr,.notDetected),
            ("centralOnly",centralOnly,.notDetected)
        ]
        var failures: [String] = []
        for (name,image,expected) in cases {
            save(image,output.appendingPathComponent(name+".png"))
            // Decode the persisted image to test the same path as a camera image.
            let frame = load(output.appendingPathComponent(name+".png"))
            let start = Date()
            let result = OC06Calibration.analyze(frame)
            let milliseconds = Date().timeIntervalSince(start)*1000
            let report: String
            if let candidate = result.candidate {
                report = String(format:"mean %.3f -> %.3f skin %.3f -> %.3f natural %.3f -> %.3f strength %.2f",
                                candidate.validation.before.mean,candidate.validation.after.mean,
                                candidate.validation.skinBefore.mean,candidate.validation.skinAfter.mean,
                                candidate.validation.naturalBefore.mean,candidate.validation.naturalAfter.mean,candidate.strength)
                let data = try JSONEncoder().encode(candidate)
                try data.write(to:output.appendingPathComponent(name+"-candidate.json"))
            } else { report = "" }
            print("\(name) \(frame.width)x\(frame.height) detected=\(result.detected) guidance=\(result.guidance.rawValue) n=\(result.samples.count) \(String(format:"%.1f",milliseconds))ms \(report)")
            if result.samples.count == 37 && name == "reference" {
                for sample in result.samples {
                    print("patch \(sample.index): observed \(sample.observed) target \(sample.target) n=\(sample.validPixelCount) spread=\(sample.spread)")
                }
            }
            if result.guidance != expected || result.detected != (expected != .notDetected)
                || (result.candidate != nil) != (expected == .ready) { failures.append(name) }
            if expected == .ready {
                let candidate = result.candidate
                if result.samples.count != 37 || result.samples.contains(where: { $0.validPixelCount < 30 })
                    || candidate == nil { failures.append(name + "-samples") }
                if ["reference","rotate90","rotate180","perspective"].contains(name),
                   result.samples.contains(where: { $0.observed != $0.target }) {
                    failures.append(name + "-target")
                }
                if ["tinted","channelMix","dim"].contains(name), let candidate,
                   !(candidate.validation.after.mean < 1
                     && candidate.validation.skinAfter.maximum <= candidate.validation.skinBefore.maximum
                     && candidate.validation.naturalAfter.mean < candidate.validation.naturalBefore.mean) {
                    failures.append(name + "-fit")
                }
            }
        }
        let manualImage = load(output.appendingPathComponent("centralOnly.png"))
        let diagnosis = OC06Calibration.centralDiagnosis(manualImage,center: CGPoint(x:0.5,y:0.5),
                                                         outerRadiusPixels: 160*Double(clean.width)/1920)
        if let diagnosis {
            print("centralOnly manual rings=\(diagnosis.samples.count) whiteClipped=\(diagnosis.whiteClipped) EV=\(diagnosis.middleGrayExposureEV)")
            if diagnosis.samples.count != 5 || !diagnosis.whiteClipped
                || abs(diagnosis.middleGrayExposureEV) > 0.02
                || diagnosis.samples.contains(where: { $0.observed != $0.target }) {
                failures.append("centralOnly-manual")
            }
        } else { failures.append("centralOnly-manual") }
        if OC06Calibration.centralDiagnosis(manualImage,center:CGPoint(x:0.05,y:0.05),outerRadiusPixels:90) != nil {
            failures.append("centralOnly-invalidROI")
        }
        print("Failures: \(failures)")
        if !failures.isEmpty { exit(1) }
    }
}
