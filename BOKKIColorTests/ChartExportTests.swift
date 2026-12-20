import XCTest
import ImageIO
@testable import BOKKIColor

@MainActor
final class ChartExportTests: XCTestCase {
    private let store = CustomChartStore()
    private let item = ChartItem(PatchChart(id: "test", title: "Synthetic", rows: 1, columns: 2,
        patches: [Patch(name: "red", spec: .hex("FF0000")), Patch(name: "green", spec: .hex("00FF00"))],
        physicalGap: 0, physicalBorder: 0))

    func testEntitlementPolicy() {
        for id in [ChartPurchase.productID, "other"] {
            for verified in [false, true] {
                for nonConsumable in [false, true] {
                    for revoked in [false, true] {
                        XCTAssertEqual(ChartPurchase.permits(productID: id, verified: verified,
                            nonConsumable: nonConsumable, revoked: revoked),
                            id == "com.bokki.checker.advanced" && verified && nonConsumable && !revoked)
                    }
                }
            }
        }
    }

    func testFreeAndPaidExport() throws {
        for (format, side) in [(ChartExportFormat.basic, 1280), (.high, 4096)] {
            let data = try ChartExport.data(item, format: format, printOptions: .init(), unlocked: format.requiresPurchase, store: store)
            let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            XCTAssertEqual(image.width, side)
            XCTAssertEqual(image.height, side / 2)
            XCTAssertEqual(image.bitsPerComponent, 8)
            XCTAssertEqual(image.colorSpace?.name, CGColorSpace.sRGB)
            let pixel = try XCTUnwrap(image.cropping(to: CGRect(x: side / 4, y: side / 4, width: 1, height: 1)))
            var components = [UInt8](repeating: 0, count: 4)
            let ctx = try XCTUnwrap(CGContext(data: &components, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: ChartExport.rgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            ctx.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            XCTAssertEqual(components[0], 255)
            XCTAssertEqual(components[1], 0)
            XCTAssertEqual(components[2], 0)
        }
        for format in [ChartExportFormat.high, .pdf, .values] {
            XCTAssertThrowsError(try ChartExport.data(item, format: format, printOptions: .init(), unlocked: false, store: store))
        }
    }

    func testExportPurchaseBoundaryIsFormatSpecific() throws {
        let free = try ChartExport.data(item, format: .basic, printOptions: .init(), unlocked: false, store: store)
        XCTAssertFalse(free.isEmpty)

        for format in [ChartExportFormat.high, .pdf, .values] {
            XCTAssertThrowsError(try ChartExport.data(item, format: format, printOptions: .init(), unlocked: false, store: store))
            XCTAssertNoThrow(try ChartExport.data(item, format: format, printOptions: .init(), unlocked: true, store: store))
        }
    }

    func testPrintAndNumericRoundtrip() throws {
        for a3 in [false, true] {
            for landscape in [false, true] {
                let options = ChartPrintOptions(a3: a3, landscape: landscape, marginMM: 15)
                let data = try ChartExport.data(item, format: .pdf, printOptions: options, unlocked: true, store: store)
                let provider = try XCTUnwrap(CGDataProvider(data: data as CFData))
                let doc = try XCTUnwrap(CGPDFDocument(provider))
                let page = try XCTUnwrap(doc.page(at: 1))
                XCTAssertEqual(page.getBoxRect(.mediaBox).width, options.page.width, accuracy: 0.01)
                XCTAssertEqual(page.getBoxRect(.mediaBox).height, options.page.height, accuracy: 0.01)
                XCTAssertTrue(options.printable.contains(ChartExport.fit(item, in: options.printable)))
                for margin in [0.0, 10, 15, 40] {
                    let area = ChartPrintOptions(a3: a3, landscape: landscape, marginMM: margin).chartArea
                    let fitted = ChartExport.fit(item, in: area)
                    XCTAssertTrue(area.contains(fitted))
                    XCTAssertEqual(fitted.midX, area.midX, accuracy: 0.0001)
                    XCTAssertEqual(fitted.midY, area.midY, accuracy: 0.0001)
                    XCTAssertEqual(fitted.width / fitted.height, ChartExport.aspect(item), accuracy: 0.0001)
                }
            }
        }
        let data = try ChartExport.data(item, format: .values, printOptions: .init(), unlocked: true, store: store)
        let decoded = try JSONDecoder().decode(PatchChart.self, from: data)
        XCTAssertEqual(ChartItem(decoded), item)
    }

    func testTargetPNGMetadataAndPurpose() throws {
        let official = ChartItem(id: "one", title: "ONE", subtitle: "", kind: .pattern(.hueWheel))
        guard case let .patches(base) = item.kind else { return XCTFail("Expected patches") }
        let photo = ChartItem(PhotoLookChart.make(palette: base, format: .classic))
        let request = UUID()
        for (chart, purpose) in [(official, ChartSendPurpose.oc06Reference), (photo, .photoLook), (item, .other)] {
            XCTAssertEqual(ChartSendPurpose(chart), purpose)
            for destination in [ChartSendDestination.cam, .filter] {
                let original = try ChartExport.data(chart, format: .basic, printOptions: .init(), unlocked: false, store: store)
                let metadata = purpose.metadata(item: chart, destination: destination, requestID: request)
                let attachment = try metadata.attaching(to: original)
                XCTAssertEqual(try ChartSendPNG.read(from: attachment), metadata)
                XCTAssertFalse(metadata.appliedToPixels)
                let originalSource = try XCTUnwrap(CGImageSourceCreateWithData(original as CFData, nil))
                let attachmentSource = try XCTUnwrap(CGImageSourceCreateWithData(attachment as CFData, nil))
                let originalImage = try XCTUnwrap(CGImageSourceCreateImageAtIndex(originalSource, 0, nil))
                let attachmentImage = try XCTUnwrap(CGImageSourceCreateImageAtIndex(attachmentSource, 0, nil))
                XCTAssertEqual(originalImage.width, attachmentImage.width)
                XCTAssertEqual(originalImage.height, attachmentImage.height)
                XCTAssertEqual(originalImage.colorSpace?.name, attachmentImage.colorSpace?.name)
                XCTAssertEqual(try XCTUnwrap(originalImage.dataProvider?.data) as Data,
                               try XCTUnwrap(attachmentImage.dataProvider?.data) as Data)
            }
        }
    }

    func testOneVector() throws {
        let one = ChartItem(id: "one", title: "ONE", subtitle: "", kind: .pattern(.hueWheel))
        for format in [ChartExportFormat.basic, .high, .pdf] {
            XCTAssertFalse(try ChartExport.data(one, format: format, printOptions: .init(), unlocked: true, store: store).isEmpty)
        }
    }
}

#if canImport(BOKKIBYOA)
final class ChartRegistrationTests: XCTestCase {
    func testCallbackIsBoundToOneFreshRequest() throws {
        let start = ContinuousClock.now
        var flow = ChartRegistration(now: start)
        let response = UUID().uuidString
        let path = "bokki-byoa-chart://register/\(flow.request)/\(response)"
        let url = try XCTUnwrap(URL(string: path))
        var other = ChartRegistration()
        XCTAssertFalse(other.accept(url))
        for invalid in [path + "?a", path + "/", path + "#fragment", String(path.dropLast())] {
            XCTAssertFalse(flow.accept(try XCTUnwrap(URL(string: invalid))))
        }
        XCTAssertFalse(flow.accept(url, now: start + .seconds(600)))
        XCTAssertTrue(flow.accept(url, now: start + .seconds(599)))
        XCTAssertEqual(flow.response, response)
        XCTAssertFalse(flow.accept(url))
    }
}
#endif

#if canImport(BOKKIBYOA)
extension ChartRegistrationTests {
    func testManagerChallengeIsBoundToRequestAndDeadline() {
        let request = UUID(), response = UUID().uuidString.lowercased()
        let packet = ChartHandoffChallenge(r: request.uuidString.lowercased(), s: response,
                                            product: "chart", expires: 145)
        XCTAssertTrue(packet.matches(request, response: response, now: 100))
        XCTAssertFalse(packet.matches(request, response: response, now: 145))
        XCTAssertFalse(packet.matches(request, response: response, now: 99))
        XCTAssertFalse(packet.matches(UUID(), response: response, now: 100))
        XCTAssertFalse(packet.matches(request, response: UUID().uuidString, now: 100))
        let other = ChartHandoffChallenge(r: packet.r, s: response, product: "other", expires: 145)
        XCTAssertFalse(other.matches(request, response: response, now: 100))
    }
}
#endif
