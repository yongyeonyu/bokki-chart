final class PairTests: XCTestCase {
    private typealias C = CameraCalibrationAnalysis
    func testRoundTrip() throws {
        func convert(_ p:Vec3,_ from:OutputSpace,_ to:OutputSpace)->Vec3 {
            ColorSpec.encoded(p, space:from).encoded(in:to).clamped(lowerBound:.zero,upperBound:Vec3(repeating:1))
        }
        func de(_ a:Vec3,_ b:Vec3)->Double { C.deltaE2000(C.lab(p3:a),C.lab(p3:b)) }
        let photo = try Data(contentsOf: XCTUnwrap(Bundle.main.url(forResource:"reference",withExtension:"png")))
        let image = try XCTUnwrap(PhotoChartExtractor.analyze(from:photo,title:"Original")?.thumbnail)
        var bytes = [UInt8](repeating:0,count:image.width*image.height*4)
        bytes.withUnsafeMutableBytes { buf in
            let c = CGContext(data:buf.baseAddress,width:image.width,height:image.height,bitsPerComponent:8,bytesPerRow:4*image.width,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height))
        }
        let holdout = PhotoLookChart.referenceColors(.one).map {convert($0,.rec709,.displayP3)}
        for name in ["hanoi_90s","istanbul_sepia","tokyo_street","sydney_print","barcelona_kodachrome"] {
            let data = try Data(contentsOf: XCTUnwrap(Bundle.main.url(forResource:name,withExtension:"cubebin")))
            let n = Int(data[8]), offset = 16+Int(data[12])
            XCTAssertEqual(data.count,offset+12*n*n*n)
            let values = data.withUnsafeBytes { (raw:UnsafeRawBufferPointer) -> [Vec3] in
                func read(_ i:Int)->Double { Double(raw.loadUnaligned(fromByteOffset:i,as:Float.self)) }
                return stride(from:offset,to:data.count,by:12).map {Vec3(read($0),read($0+4),read($0+8))}
            }
            let table = PhotoLookCube(side:n,values:values)
            func filter(_ p:Vec3)->Vec3 {convert(table.sample(convert(p,.displayP3,.sRGB)),.sRGB,.displayP3)}
            var filtered = bytes
            for i in stride(from:0,to:bytes.count,by:4) {
                let rgb = Vec3(Double(bytes[i]),Double(bytes[i+1]),Double(bytes[i+2])) / 255
                let out = table.sample(rgb)
                for k in 0..<3 {filtered[i+k] = UInt8(clamping:Int((out[k]*255).rounded()))}
            }
            let palette = try XCTUnwrap(PhotoChartExtractor.chart(rgba:filtered,title:name,maxColors:32))
            let chart = PhotoLookChart.make(palette:palette,format:.classic,areaSamples:PhotoChartExtractor.areaSamples(filtered))
            let look = try XCTUnwrap(PhotoLookLUT(chart:chart))
            let encoded = try look.export(input:.rec709,source:nil,confirmed:true,unlocked:true)
            let imported = try CubeLUTParser().parse(String(decoding:encoded,as:UTF8.self))
            func back(_ p:Vec3) -> Vec3 {
                let q = convert(p,.displayP3,.sRGB)
                let c = imported.sample(red:q.x,green:q.y,blue:q.z)
                return convert(Vec3(c.red,c.green,c.blue),.sRGB,.displayP3)
            }
            let cube = try PhotoLookCube.parse(encoded)
            func estimated(_ p:Vec3)->Vec3 {convert(cube.sample(convert(p,.displayP3,.rec709)),.rec709,.displayP3)}
            func avg(_ f:(Vec3)->Double)->Double {holdout.map(f).reduce(0,+)/Double(holdout.count)}
            var sum = 0.0, base = 0.0, count = 0.0
            for i in stride(from:0,to:bytes.count,by:4) {
                let src = Vec3(Double(bytes[i]), Double(bytes[i+1]), Double(bytes[i+2])) / 255
                let dst = Vec3(Double(filtered[i]), Double(filtered[i+1]), Double(filtered[i+2])) / 255
                let before = convert(src,.sRGB,.displayP3)
                let target = convert(dst,.sRGB,.displayP3)
                sum += de(back(before),target)
                base += de(before,target)
                count += 1
            }
            print("PAIR",name,"photoPixels",count,"photoBase",base/count,"photoEstimate",sum/count)
            func png(_ pixels: [UInt8]) throws -> Data {
                let provider = try XCTUnwrap(CGDataProvider(data: Data(pixels) as CFData))
                let img = try XCTUnwrap(CGImage(width:image.width,height:image.height,bitsPerComponent:8,
                    bitsPerPixel:32,bytesPerRow:image.width*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,
                    bitmapInfo:CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                    provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent))
                return try XCTUnwrap(UIImage(cgImage:img).pngData())
            }
            do {
                let fit = try PhotoPairFit.fit(original:png(bytes),graded:png(filtered))
                let pair = StoredPhotoCube(cube:fit.cube, profile:.rec709, paired:true)
                let restored = pair.chart(format:.one, amount:1, name:name, id:name)
                let model = try XCTUnwrap(PhotoLookLUT(chart:restored))
                let file = try model.export(input:.sRGB,source:nil,confirmed:true,unlocked:true)
                let importedPair = try CubeLUTParser().parse(String(decoding:file,as:UTF8.self))
                func pairBack(_ p:Vec3) -> Vec3 {
                    let q = convert(p,.displayP3,.sRGB)
                    let c = importedPair.sample(red:q.x,green:q.y,blue:q.z)
                    return convert(Vec3(c.red,c.green,c.blue),.sRGB,.displayP3)
                }
                var total = 0.0
                for i in stride(from:0,to:bytes.count,by:4) {
                    let src = Vec3(Double(bytes[i]),Double(bytes[i+1]),Double(bytes[i+2])) / 255
                    let dst = Vec3(Double(filtered[i]),Double(filtered[i+1]),Double(filtered[i+2])) / 255
                    total += de(pairBack(convert(src,.sRGB,.displayP3)),convert(dst,.sRGB,.displayP3))
                }
                print("DUAL",name,"coverage",fit.coverage,"error",fit.meanError,"photo",total/count,"holdout",avg{de(pairBack($0),filter($0))})
            } catch { print("DUAL",name,"rejected",error) }
            let direct = try CubeLUTParser().parse(String(decoding:table.data(metadata:["sRGB control"]),as:UTF8.self))
            let directError = avg { p in
                let q = convert(p,.displayP3,.sRGB)
                let c = direct.sample(red:q.x,green:q.y,blue:q.z)
                return de(convert(Vec3(c.red,c.green,c.blue),.sRGB,.displayP3),filter(p))
            }
            print("PAIR",name,"direct",directError)
            print("PAIR",name,"baseline",avg{de($0,filter($0))},"importVsChart",avg{de(back($0),estimated($0))},"importVsFilter",avg{de(back($0),filter($0))},"estimate",avg{de(estimated($0),filter($0))})
            for (path,obs) in [("Filter",Ref.patches.map{filter($0.p3)}),("Chart",chart.patches.map{$0.spec.encoded(in:.displayP3)})] {
                guard let sol = Ref.solve(obs) else {print("PAIR",path,"no fit");continue}
                func cal(_ p:Vec3)->Vec3 {C.gamma(sol.matrix * C.linear(p))}
                print("PAIR",path,"trusted",Ref.accepted(sol),"restore",avg{de(cal(filter($0)),$0)},"calAsLook",avg{de(cal($0),filter($0))},"inverseAsLook",avg{de(C.gamma(sol.matrix.inverse * C.linear($0)),filter($0))})
            }
        }
    }
}
