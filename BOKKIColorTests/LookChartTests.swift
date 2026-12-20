import UIKit
import XCTest
@testable import BOKKIColor

final class LookChartTests: XCTestCase {
    func testEveryBundledLookCanBeSentToFilter() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "LookPalette", withExtension: "json"))
        let source = try JSONDecoder().decode([CityLook].self, from: Data(contentsOf: url))
        XCTAssertFalse(source.isEmpty)
        XCTAssertEqual(source.map(\.id), CityLook.library.map(\.id))
        let original = try XCTUnwrap(source.first?.levels.first)
        var messages = Set<String>()
        for look in CityLook.library {
            XCTAssertEqual(look.levels[0], original, look.id)
            for camera in Osmo.allCases {
                for log in [true, false] {
                    for level in 0...10 {
                        let payload = try XCTUnwrap(look.payload(camera: camera, log: log, level: level))
                        XCTAssertTrue(messages.insert(payload).inserted, payload)
                        XCTAssertEqual(payload, "BOKKI:1:\(camera == .pocket ? "P3" : "A6"):\(log ? "M" : "N"):\(level):\(look.id)")
                        XCTAssertLessThanOrEqual(payload.utf8.count, 100)
                    }
                }
            }
        }
    }

    func testPocketRomeAndActionNormal() throws {
        let rome = try XCTUnwrap(CityLook.library.first { $0.name == "Rome" })
        XCTAssertEqual(rome.payload(camera: .pocket, log: true, level: 8),
                       "BOKKI:1:P3:M:8:shotguide-golden_years_film")
        XCTAssertEqual(rome.payload(camera: .action, log: false, level: 0),
                       "BOKKI:1:A6:N:0:shotguide-golden_years_film")
        for invalid in [-1, 11] {
            XCTAssertNil(rome.payload(camera: .pocket, log: true, level: invalid))
        }
    }

    func testRejectsAmbiguousOrBrokenSamples() {
        let levels = Array(repeating: Array(repeating: 0, count: 24), count: 11)
        func look(_ id: String, _ data: [[Int]]) -> CityLook {
            CityLook(id: id, name: "Test", group: "Test", levels: data)
        }
        let valid = look("shotguide-valid", levels)
        let repeated = look("shotguide-repeat", levels)
        var invalidColor = levels
        invalidColor[10][23] = 0x1000000
        var shortRow = levels
        shortRow[0].removeLast()
        let input = [valid, repeated, repeated, look("shotguide-color", invalidColor),
                     look("shotguide-row", shortRow), look("shotguide-count", Array(levels.dropFirst())),
                     look("shotguide-", levels), look("shotguide-bad:id", levels),
                     look("shotguide-" + String(repeating: "a", count: 90), levels)]
        XCTAssertEqual(CityLook.validated(input).map(\.id), [valid.id])
    }
}

final class LookWorkflowTests: XCTestCase {
    func testSavedSetupRestoresExactCodeWithoutMixingCameras() throws {
        let pocket = LookRecipe(camera: .pocket, log: true, city: "shotguide-golden_years_film", level: 8)
        let action = LookRecipe(camera: .action, log: false, city: pocket.city, level: 0)
        let saved = action.toggled(in: pocket.toggled(in: Data()))
        let restored = LookRecipe.saved(in: saved)
        XCTAssertEqual(restored, [action, pocket])
        XCTAssertEqual(restored.compactMap { $0.look?.payload(camera: $0.camera, log: $0.log, level: $0.level) },
                       ["BOKKI:1:A6:N:0:shotguide-golden_years_film", "BOKKI:1:P3:M:8:shotguide-golden_years_film"])
        XCTAssertEqual(LookRecipe.saved(in: action.toggled(in: saved)), [pocket])
        let stale = LookRecipe(camera: .action, log: true, city: "shotguide-missing", level: 4)
        let invalid = LookRecipe(camera: .action, log: false, city: pocket.city, level: 11)
        let mixed = try JSONEncoder().encode([stale, pocket, pocket, invalid])
        XCTAssertEqual(LookRecipe.saved(in: mixed), [pocket])
        XCTAssertTrue(LookRecipe.saved(in: Data("invalid".utf8)).isEmpty)
    }

    func testInputConversionLinksAndFilesAreCameraSpecific() {
        XCTAssertEqual(Osmo.action.download.lastPathComponent, "dji-osmo-action-6-d-log-m-to-rec-709-lut")
        XCTAssertEqual(Osmo.pocket.download.lastPathComponent, "osmo-pocket-3-dlog-to-rec709")
        XCTAssertEqual(Osmo.action.file, "Action6-DLogM-709.cube")
        XCTAssertEqual(Osmo.pocket.file, "Pocket3-DLogM-709.cube")
    }
}

extension LookWorkflowTests {
    func testRealPhotoPipelineAgainstReferencePatches() async throws {
        let library = CityLook.library
        let patches = try XCTUnwrap(library.first?.levels.first)
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let buffer = try XCTUnwrap(CGContext(data: nil, width: 24, height: 1, bitsPerComponent: 8,
            bytesPerRow: 96, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let bytes = try XCTUnwrap(buffer.data).assumingMemoryBound(to: UInt8.self)
        func channel(_ packed: Int, _ c: Int) -> Int { packed >> (16 - c * 8) & 255 }
        for (i, rgb) in patches.enumerated() {
            for c in 0..<3 { bytes[4*i+c] = UInt8(channel(rgb, c)) }
            bytes[4*i+3] = 255
        }
        let original = try XCTUnwrap(buffer.makeImage())
        let renderer = PhotoLookRenderer.shared
        let invalid = await renderer.thumbnail(Data([0, 1, 2]))
        XCTAssertNil(invalid)
        let png = try XCTUnwrap(UIImage(cgImage: original).pngData())
        let loaded = await renderer.thumbnail(png)
        let photo = try XCTUnwrap(loaded)
        XCTAssertEqual(photo.width, 24)
        let unknown = await renderer.render(photo, id: "shotguide-unknown", level: 8)
        XCTAssertNil(unknown)
        for level in [0, 8, 10] {
            var errors: [Int] = []
            for look in library {
                let rendered = await renderer.render(photo, id: look.id, level: level)
                let output = try XCTUnwrap(rendered, look.id)
                if level == 0 { XCTAssertTrue(output === photo) }
                buffer.draw(output, in: CGRect(x: 0, y: 0, width: 24, height: 1))
                for (i, rgb) in look.levels[level].enumerated() {
                    for c in 0..<3 {
                        errors.append(abs(Int(bytes[4*i+c]) - channel(rgb, c)))
                    }
                }
            }
            errors.sort()
            let mean = Double(errors.reduce(0,+)) / Double(errors.count)
            let p95 = errors[errors.count * 95 / 100]
            let maximum = try XCTUnwrap(errors.last)
            print("LOOK photo level \(level) mean \(mean) p95 \(p95) maximum \(maximum)")
            XCTAssertLessThan(mean, 1.5)
            XCTAssertLessThanOrEqual(p95, 5)
            XCTAssertLessThanOrEqual(maximum, 26)
        }
    }
}

extension LookWorkflowTests {
    func testOneUnsupportedEntryDoesNotEraseGoodBookmarksOrFutureFields() throws {
        let bytes = Data(#"""
        [
          {"camera":"A6","log":false,"city":"shotguide-lisbon_polaroid","level":0},
          {"camera":"future","mode":"extra"},
          null,
          {"camera":"P3","log":true,"city":"shotguide-golden_years_film","level":"8"},
          {"camera":"P3","log":true,"city":"shotguide-golden_years_film","level":8},
          {"camera":"A6","log":false,"city":"shotguide-porto_film","level":0}
        ]
        """#.utf8)
        let porto = LookRecipe(camera: .action, log: false, city: "shotguide-porto_film", level: 0)
        let rome = LookRecipe(camera: .pocket, log: true, city: "shotguide-golden_years_film", level: 8)
        XCTAssertEqual(LookRecipe.saved(in: bytes), [porto, rome])
        let removed = porto.toggled(in: bytes)
        XCTAssertEqual(LookRecipe.saved(in: removed), [rome])
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: removed) as? [Any])
        XCTAssertEqual((rows.first as? [String: String])?["mode"], "extra")
        XCTAssertEqual(LookRecipe.saved(in: porto.toggled(in: removed)), [porto, rome])
    }

    func testLegacyLookSelectionsAndStaleIDs() throws {
        for (old, new) in [("lisbon_polaroid", "porto_film"), ("quebec_autumn", "kyoto_film"),
                           ("hong_kong_street", "tokyo_street"), ("hong_kong_90s", "hanoi_90s")] {
            let oldRecipe = LookRecipe(camera: .pocket, log: true, city: "shotguide-" + old, level: 8)
            let restored = try XCTUnwrap(LookHandoff(oldRecipe))
            XCTAssertEqual(restored.id, "BOKKI:1:P3:M:8:shotguide-" + new)
            XCTAssertEqual(restored.look.id, "shotguide-" + new)
        }
        for city in ["shotguide-unknown", "shotguide-sokcho_backlight", "shotguide-naples_print", "shotguide-london_grey"] {
            let item = LookRecipe(camera: .pocket, log: false, city: city, level: 10)
            XCTAssertNil(CityLook.resolve(city))
            XCTAssertNil(LookHandoff(item))
            XCTAssertEqual(item.toggled(in: Data()), Data())
        }
        for level in [-1, 11] {
            XCTAssertNil(LookHandoff(LookRecipe(camera: .action, log: true, city: "shotguide-porto_film", level: level)))
        }
    }

    func testAdaptiveQRVersions() throws {
        XCTAssertEqual(CityLook.adaptiveIDs, Set(ChartAdaptiveLook.names.keys))
        for city in CityLook.library {
            for camera in Osmo.allCases {
                for log in [true, false] {
                    for level in 0...10 {
                        let recipe = LookRecipe(camera: camera, log: log, city: city.id, level: level)
                        let shot = try XCTUnwrap(LookHandoff(recipe, adaptive: true))
                        let enabled = !log && level > 0 && CityLook.adaptiveIDs.contains(city.id)
                        XCTAssertEqual(shot.adaptive, enabled)
                        XCTAssertEqual(shot.id, "BOKKI:\(enabled ? 2 : 1):\(camera.rawValue):\(log ? "M" : "N"):\(level):\(city.id)")
                        XCTAssertFalse(try XCTUnwrap(LookHandoff(recipe)).adaptive)
                        if enabled { XCTAssertNotNil(shot.qrImage()) }
                    }
                }
            }
        }
    }

    func testGuideAndQRShareTheSameSelection() throws {
        XCTAssertEqual(LookHandoff.filterURL.absoluteString, "bokkifilter://chart")
        XCTAssertNil(LookHandoff.filterURL.query)
        XCTAssertEqual(Osmo.pocket.downloadName, "DJI OSMO Pocket 3 D-Log M to Rec.709 V1.cube")
        XCTAssertEqual(Osmo.action.downloadName, "DJI OSMO Action 6 D-LogM to Rec.709 LUT-11.17.cube")
        for camera in Osmo.allCases {
            for log in [true, false] {
                for level in [0, 8, 10] {
                    let shot = try XCTUnwrap(LookHandoff(LookRecipe(camera: camera, log: log,
                                                                   city: "shotguide-golden_years_film", level: level)))
                    XCTAssertEqual(shot.camera, camera)
                    XCTAssertEqual(shot.log, log)
                    XCTAssertEqual(shot.level, level)
                    XCTAssertEqual(shot.look.name, "Rome")
                    XCTAssertEqual(shot.id, "BOKKI:1:\(camera.rawValue):\(log ? "M" : "N"):\(level):shotguide-golden_years_film")
                    let code = try XCTUnwrap(shot.qrImage())
                    XCTAssertEqual(code.width, code.height)
                    XCTAssertGreaterThan(code.width, 20)
                }
            }
        }
    }
}

extension LookWorkflowTests {
    func testUnreadableLibraryIsNeverOverwrittenBySavingOneRecipe() {
        let shot = LookRecipe(camera: .pocket, log: true, city: "shotguide-golden_years_film", level: 8)
        for text in ["{", "null", "{}", #"{"version":2,"items":[]}"#, "[1,"] {
            let data = Data(text.utf8)
            XCTAssertEqual(shot.toggled(in: data), data)
        }
        XCTAssertEqual(LookRecipe.saved(in: shot.toggled(in: Data())), [shot])
    }

    func testReopeningShotUsesFilmedProfileAndStrengthAfterSelectionChanges() throws {
        var draft = LookRecipe(camera: .action, log: false, city: "shotguide-kyoto_film", level: 0)
        let shot = try XCTUnwrap(LookHandoff(draft))
        draft = LookRecipe(camera: .pocket, log: true, city: "shotguide-golden_years_film", level: 10)
        let next = try XCTUnwrap(LookHandoff(draft))
        XCTAssertNotEqual(next.id, shot.id)
        XCTAssertEqual(shot.id, "BOKKI:1:A6:N:0:shotguide-kyoto_film")
        let first = try XCTUnwrap(shot.qrImage()?.dataProvider?.data)
        let second = try XCTUnwrap(shot.qrImage()?.dataProvider?.data)
        XCTAssertTrue(CFEqual(first, second))
    }
}

extension LookWorkflowTests {
    func testCAMConditionsStayOutOfFilterAndBookmarks() async throws {
        let supported = Set(["Seoul", "Otaru", "Jeonju", "Rome", "Tokyo"])
        let renderer = PhotoLookRenderer.shared
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let buffer = try XCTUnwrap(CGContext(data: nil, width: 24, height: 1, bitsPerComponent: 8,
                                             bytesPerRow: 96, space: space,
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let bytes = try XCTUnwrap(buffer.data).assumingMemoryBound(to: UInt8.self)
        var checked = 0
        for look in CityLook.library {
            for option in SensorPreview.allCases.dropFirst() {
                let sample = option.sample(look)
                guard supported.contains(look.name) else {
                    XCTAssertNil(sample)
                    continue
                }
                let variant = try XCTUnwrap(sample)
                XCTAssertNil(CityLook.resolve(variant.key))
                XCTAssertEqual(variant.levels.first, look.levels.first)
                for (i, value) in look.levels[0].enumerated() {
                    for c in 0..<3 { bytes[4*i+c] = UInt8((value >> (16 - c*8)) & 255) }
                    bytes[4*i+3] = 255
                }
                let photo = try XCTUnwrap(buffer.makeImage())
                for level in [0, 8, 10] {
                    let image = await renderer.render(photo, id: variant.key, level: level)
                    let output = try XCTUnwrap(image)
                    if level == 0 { XCTAssertTrue(output === photo) }
                    buffer.draw(output, in: CGRect(x: 0, y: 0, width: 24, height: 1))
                    var error = 0
                    for (i, value) in variant.levels[level].enumerated() {
                        for c in 0..<3 { error += abs(Int(bytes[4*i+c]) - ((value >> (16 - c*8)) & 255)) }
                    }
                    XCTAssertLessThan(Double(error) / 72, 2.0, variant.key)
                    XCTAssertEqual(look.payload(camera: .pocket, log: true, level: level),
                                   "BOKKI:1:P3:M:\(level):\(look.id)")
                }
                checked += 1
            }
        }
        XCTAssertEqual(checked, 15)
    }
}

extension LookWorkflowTests {
    func testAdaptiveSeoulUsesTheWholeSceneAndKeepsZero() async throws {
        let id = ChartPhotoPipeline.seoulID
        let renderer = PhotoLookRenderer.shared
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8,
                                          bytesPerRow: 256, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        func center(_ photo: CGImage) -> Int {
            ctx.draw(photo, in: CGRect(x: 0, y: 0, width: 64, height: 64))
            return Int(ctx.data!.assumingMemoryBound(to: UInt8.self)[32 * 256 + 32 * 4])
        }
        var base = [Int](), adjusted = [Int]()
        for bg: CGFloat in [0, 1] {
            ctx.setFillColor(red: bg, green: bg, blue: bg, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            ctx.setFillColor(red: 0.33, green: 0.33, blue: 0.33, alpha: 1)
            ctx.fill(CGRect(x: 24, y: 24, width: 16, height: 16))
            let photo = try XCTUnwrap(ctx.makeImage())
            let untouched = await renderer.render(photo, id: id, level: 0, adaptive: true)
            XCTAssertTrue(untouched === photo)
            let normal = await renderer.render(photo, id: id, level: 8)
            let scene = await renderer.render(photo, id: id, level: 8, adaptive: true)
            base.append(center(try XCTUnwrap(normal)))
            adjusted.append(center(try XCTUnwrap(scene)))
            for other in ["shotguide-berlin_gray", id + "@3200-5500"] {
                let expected = await renderer.render(photo, id: other, level: 8)
                let guarded = await renderer.render(photo, id: other, level: 8, adaptive: true)
                XCTAssertEqual(center(try XCTUnwrap(expected)), center(try XCTUnwrap(guarded)))
            }
        }
        XCTAssertEqual(base[0], base[1])
        XCTAssertGreaterThan(adjusted[0], adjusted[1])
    }
}

extension LookWorkflowTests {
    func testFiveAdaptiveLooksOnSamePatches() async throws {
        let renderer = PhotoLookRenderer.shared
        XCTAssertEqual(Set(ChartAdaptiveLook.names.values), ["Seoul", "Rome", "Tokyo", "Otaru", "Jeonju"])
        for (id, name) in ChartAdaptiveLook.names {
            let look = try XCTUnwrap(CityLook.resolve(id))
            XCTAssertEqual(look.name, name)
            let code = look.payload(camera: .action, log: false, level: 8)
            XCTAssertEqual(code, "BOKKI:1:A6:N:8:" + id)
            for bright in [true, false] {
                let input = try XCTUnwrap(ChartPhotoPipeline.chart(look.levels[0], bright: bright))
                let original = await renderer.render(input, id: id, level: 0, adaptive: true)
                XCTAssertTrue(original === input)
                let a = await renderer.render(input, id: id, level: 8, adaptive: true)
                let b = await renderer.render(input, id: id, level: 8, adaptive: true)
                let first = try XCTUnwrap(a)
                let second = try XCTUnwrap(b)
                XCTAssertEqual(first.width, input.width)
                XCTAssertEqual(first.height, input.height)
                XCTAssertEqual(UIImage(cgImage: first).pngData(), UIImage(cgImage: second).pngData(), name)
            }
        }
    }
}

#if canImport(BOKKIBYOA)
extension LookWorkflowTests {
    func testAgentRechecksLatestOfferBeforeExecution() {
        let recipe = LookRecipe(camera: .pocket, log: false, city: "shotguide-summer_platform", level: 8)
        let offer = ChartOffer(recipe)
        XCTAssertTrue(offer.isCurrent(offer.proposal, active: true, latest: offer, current: recipe))
        XCTAssertFalse(offer.isCurrent(offer.proposal, active: false, latest: offer, current: recipe))
        XCTAssertFalse(offer.isCurrent(offer.proposal, active: true, latest: nil, current: recipe))
        XCTAssertFalse(offer.isCurrent(offer.proposal, active: true, latest: ChartOffer(recipe), current: recipe))
    }

    func testAgentApprovalIsBoundToSelectionAndCommand() throws {
        let recipe = LookRecipe(camera: .pocket, log: false, city: "shotguide-summer_platform", level: 8)
        let offer = ChartOffer(recipe)
        let copy = try JSONDecoder().decode(ChartOffer.self, from: JSONEncoder().encode(offer))
        XCTAssertTrue(offer.permits(copy.proposal, current: recipe, approved: true))
        XCTAssertFalse(offer.permits(copy.proposal, current: recipe, approved: false))
        XCTAssertFalse(offer.permits(ChartOffer(recipe).proposal, current: recipe, approved: true))
        XCTAssertFalse(offer.permits(copy.proposal, current: .init(camera: .action, log: false, city: recipe.city, level: 8), approved: true))
        XCTAssertFalse(offer.permits(copy.proposal, current: .init(camera: .pocket, log: false, city: recipe.city, level: 9), approved: true))
    }
}
#endif

#if canImport(BOKKIBYOA)
import BOKKIBYOA
extension LookWorkflowTests {
    func testManagerLinkContainsOnlyProduct() throws {
        let url = try XCTUnwrap(BYOAManagement.openURL(product: "chart"))
        XCTAssertEqual(url.absoluteString, "bokkibyoa://manage/chart")
        XCTAssertEqual(BYOAManagement.product(from: url), "chart")
        XCTAssertNil(BYOAManagement.openURL(product: "chart?extra=1"))
    }
}
#endif
