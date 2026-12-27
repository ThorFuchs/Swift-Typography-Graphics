import FontPackEmoji
import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import Typography
import XCTest
@testable import TypographyGraphics
#if canImport(CoreGraphics)
import CoreGraphics
#endif

final class ColorGlyphTests: XCTestCase {
    private let red = PaintOperation.Ink(red: 255, green: 0, blue: 0), blue = PaintOperation.Ink(red: 0, green: 0, blue: 255)
    private let area = GlyphBounds(minX: 0, minY: 0, maxX: 100, maxY: 100)

    private func emoji(_ id: String) throws -> OutlineFace {
        try FaceResolver.bundled().outlineFace(FaceRequest(.familyID(id), size: 12, resourceKind: .emoji))
    }
    private func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ ink: PaintOperation.Ink) -> PaintOperation {
        let b = GlyphBounds(minX: x, minY: y, maxX: x + width, maxY: y + height)
        return .clip(b.rectangle, b, .fill(.solid(ink)))
    }
    private func run(_ operation: PaintOperation) -> ColorGlyphRun {
        ColorGlyphRun([.init(x: 0, y: 0, bounds: area, operation: operation)], advance: 100, unitsPerEm: 100)
    }
    private func brush(_ fill: GlyphFill) throws -> PaintOperation.Brush { try .init(fill, foreground: GlyphColor(red: 1, green: 2, blue: 3)) }

    func testEveryColourGlyphOfTheseFontsCanBeDrawn() throws {
        for (id, count, step) in [("blobmoji-2", 4291, 8), ("fluent-flat", 3145, 4)] {
            let face = try emoji(id)
            var drawn = 0
            for start in stride(from: 1, to: count, by: 64 * step) {
                for painting in try face.paintings(glyphs: (0..<64).map { UInt16(start + $0) }) {
                    drawn += try ColorGlyphRun(painting, unitsPerEm: face.metrics.unitsPerEm).bounds == nil ? 0 : 1
                }
            }
            XCTAssertGreaterThan(drawn, 300, id)
        }
    }

    func testTextIsShapedAndPlaced() throws {
        let face = try emoji("fluent-flat")
        let one = try ColorGlyphRun("👍🏽", face: face), two = try ColorGlyphRun("👍🏽😀", face: face)
        XCTAssertEqual(one.glyphs.count, 1)
        XCTAssertEqual(two.glyphs.map(\.x), [0, 1275])
        XCTAssertEqual(two.advance, 2550)
        XCTAssertEqual(two.bounds?.maxX, 1275 + 1180)
        XCTAssertThrowsError(try ColorGlyphRun("😀", face: emoji("noto-3d-emoji"))) {
            XCTAssertEqual($0 as? ColorGlyphError, .unsupportedFormat(formats: ["sbix"]))
        }
    }

    func testBrushes() throws {
        let stops = [GlyphGradientStop]()
        let a = GlyphPoint(x: 0, y: 0), b = GlyphPoint(x: 100, y: 0)
        XCTAssertEqual(try brush(.radial(startCenter: a, startRadius: 5, endCenter: a, endRadius: 2, stops: stops, extend: .pad)), .radial(a, 2, a, 5, []))
        XCTAssertThrowsError(try brush(.radial(startCenter: a, startRadius: 5, endCenter: b, endRadius: 5, stops: stops, extend: .pad)))
        XCTAssertThrowsError(try brush(.linear(start: a, end: b, stops: stops, extend: .reflect)))
        XCTAssertThrowsError(try brush(.sweep(center: a, startAngle: 0, endAngle: 90, stops: stops, extend: .pad)))
    }

    /// Between red and transparent blue, premultiplied mixing stays red for longer.
    func testStopsMixPremultiplied() {
        var clear = blue
        clear.alpha = 0
        let stops = PaintOperation.Stop.unpremultiplied([.init(offset: 0, color: red), .init(offset: 1, color: clear)])
        XCTAssertEqual(stops.count, 9)
        XCTAssertEqual(stops[4], .init(offset: 0.5, color: .init(red: 255, green: 0, blue: 0, alpha: 0.5)))
        XCTAssertEqual(PaintOperation.Stop.unpremultiplied([.init(offset: 0, color: red), .init(offset: 1, color: blue)]).count, 2)
    }

    func testFillWithoutOutlineHasNoExtent() throws {
        XCTAssertThrowsError(try PaintOperation.fill(.solid(red)).extent())
        XCTAssertEqual(try PaintOperation.masked(.fill(.solid(red)), by: box(1, 2, 3, 4, blue)).extent(), GlyphBounds(minX: 1, minY: 2, maxX: 4, maxY: 6))
        XCTAssertEqual(try PaintOperation.transform(.init(a: 0, b: 1, c: -1, d: 0), box(1, 2, 3, 4, blue)).extent(), GlyphBounds(minX: -6, minY: 1, maxX: -2, maxY: 4))
    }

    func testSVG() throws {
        var half = blue
        half.alpha = 0.5
        XCTAssertEqual(run(box(0, 0, 10, 20, half)).svgFragment(x: 3, y: 4, size: 50, idPrefix: "a"),
                       ##"<g transform="matrix(0.5 0 0 -0.5 3 4)"><path d="M0 0L10 0L10 20L0 20Z" fill="#0000ff" fill-opacity="0.5"/></g>"##)
        let masked = run(.masked(.fill(.solid(red)), by: box(0, 0, 10, 20, half))).svgFragment(size: 100, idPrefix: "m")
        XCTAssertTrue(masked.contains(##"<mask id="m-0" maskUnits="userSpaceOnUse" x="0" y="0" width="100" height="100"><path d="M0 0L10 0L10 20L0 20Z" fill="#ffffff" fill-opacity="0.5"/></mask>"##))
        XCTAssertTrue(masked.contains(##"<g mask="url(#m-0)"><rect x="0" y="0" width="100" height="100" fill="#ff0000"/></g>"##))
        let blended = run(.blended(box(0, 0, 10, 10, red), .softLight, onto: box(0, 0, 10, 10, blue))).svgFragment(size: 100, idPrefix: "b")
        XCTAssertTrue(blended.contains(#"<g style="isolation:isolate"><path"#) && blended.contains(#"<g style="mix-blend-mode:soft-light"><path"#))
        let document = try ColorGlyphRun("🇩🇪", face: emoji("blobmoji-2")).svg(size: 64)
        XCTAssertTrue(XMLParser(data: Data(document.utf8)).parse())
        XCTAssertTrue(document.contains(#"id="glyph-0""#))
    }

    #if canImport(CoreGraphics)
    /// sRGB, white below, 256 pixels square, y up.
    private func pixels(_ draw: (CGContext) -> Void) throws -> [UInt8] {
        let context = try XCTUnwrap(CGContext(data: nil, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 1024,
                                              space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
        draw(context)
        return Array(UnsafeRawBufferPointer(start: try XCTUnwrap(context.data), count: 1024 * 256))
    }
    /// The colour at a place in font units, with 100 units for the whole picture.
    private func color(_ all: [UInt8], _ x: Double, _ y: Double) -> [UInt8] {
        let i = (255 - Int(y * 2.56)) * 1024 + Int(x * 2.56) * 4
        return Array(all[i..<(i + 3)])
    }

    /// The source covers only a part of the backdrop and the backdrop only a part of the source.
    func testCoreGraphicsMasksAndBlends() throws {
        let masked = try pixels { run(.masked(box(20, 0, 80, 100, red), by: box(0, 0, 50, 100, blue))).draw(in: $0, size: 256) }
        XCTAssertEqual(color(masked, 10, 50), [255, 255, 255], "backdrop outside the source")
        XCTAssertEqual(color(masked, 35, 50), [255, 0, 0])
        XCTAssertEqual(color(masked, 80, 50), [255, 255, 255], "source outside the backdrop")
        let blended = try pixels { run(.blended(box(20, 0, 80, 100, red), .multiply, onto: box(0, 0, 50, 100, blue))).draw(in: $0, size: 256) }
        XCTAssertEqual(color(blended, 10, 50), [0, 0, 255])
        XCTAssertEqual(color(blended, 35, 50), [0, 0, 0])
        XCTAssertEqual(color(blended, 80, 50), [255, 0, 0], "the page below does not take part")
    }

    /// Whole glyphs against Skia's own COLR version 1 drawing (skia-python 144): 200 pixels per em
    /// at (4, 52), the mean colour of 16 by 16 squares.
    func testCoreGraphicsDrawsLikeSkia() throws {
        for (id, glyph, reference) in Self.skia {
            let face = try emoji(id), run = try ColorGlyphRun(face.painting(glyph: glyph), unitsPerEm: face.metrics.unitsPerEm)
            for flipped in [false, true] {
                let all = try pixels { context in
                    if flipped { context.translateBy(x: 0, y: 256); context.scaleBy(x: 1, y: -1) }
                    run.draw(in: context, at: CGPoint(x: 4, y: flipped ? 204 : 52), size: 200, flipped: flipped)
                }
                let expected = [UInt8](try XCTUnwrap(Data(base64Encoded: reference)))
                var worst = 0.0, sum = 0.0
                for i in 0..<768 {
                    let row = i / 48, column = i / 3 % 16, channel = i % 3
                    var mean = 0.0
                    for y in 0..<16 { for x in 0..<16 { mean += Double(all[(row * 16 + y) * 1024 + (column * 16 + x) * 4 + channel]) / 256 } }
                    let difference = abs(mean - Double(expected[i]))
                    worst = max(worst, difference)
                    sum += difference
                }
                XCTAssertLessThan(sum / 768, 1.5, "\(id) \(glyph) flipped \(flipped)")
                XCTAssertLessThan(worst, 16, "\(id) \(glyph) flipped \(flipped)")
            }
        }
    }

    private static let skia: [(String, UInt16, String)] = [
        ("blobmoji-2", 2028, """
            ////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////\
            //////////////////76/uqy/dp1/dNc/dNc/dp0/uqv//34/////////////////////////////vLQ/Ms8/MIb/MIb/MIb/MIb/MIb/MIb/Mo4/vHK////////////\
            /////////vTU/MUm/MIb/MIb/MIb/MIb/MIb/MIb/MIb/MIb/MQj/vLO//////////////78/c1C/MIb974ctY8i974b/MIb/MIb+cAbuZIi9b0c/MIb/Ms9//76////\
            /////uu2/MIb/MIbsYwiLy8vrooj/MIb/MIbu5MhLy8vpIMk/MIb/MIb/umu/////////dZm/MIb/MIb3aweX1Eq2ake/MIb/MIb47AdYFIq0qQf/MIb/MIb/dRd////\
            /////Mcs/MIb/MIb/MIc/MIb/MIb/MIb/MIb/MIb/MIb/MId/MIb/MIb/MUl//78//nn/MIb/MIb/MIb9sue+OTQ+urB+uaw+uav+uq/+OXP9c2q/MIb/MIb/MIb//be\
            /vLN/MIb/MIb/MIb8Isk52Yr52kw6HI76XI86Gox52Yr7oUl/MIb/MIb/MIb/u/F/u/C/MIb/MIb/MIb+70c7YAm52Yr52Yr52Yr52Yr7Hwn+rsc/MIb/MIb/MIb/uy4\
            //nn/MYp/MIb/MIb/MIb/MIb96of8pQj8ZQj9qgf/MEb/MIb/MIb/MIb/MUl//fh//////bc/dVi/MMe/MIb/MIb/MIb/MIb/MIb/MIb/MIb/MIb/MIc/dNa/vTV////\
            //////////////rr/uqx/d+H/dhu/dVi/dVi/ddq/d6D/ums//jn////////////////////////////////////////////////////////////////////////////
            """),
        ("blobmoji-2", 4101, """
            ////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////\
            /////////////////////////////////////////////////////////////////v7+ubm5bm5uRUVFNzc3QUFBWlpafX19oqKiwsLC29vb6Ojo3Nzct7e3ampqy8vL\
            09PTBAQEAAAAAAAAAAAAAAAAAAAAAAAAAQEBAgICAgICAgICAgICAQEBAQEBwsLC09PTAwMDAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQEBwsLC\
            09PTDgMDRgAAaQAAdgAAbAAAVQAANgAAFAAAAAAAAAAAAAAAAAAABgAAPgEB2MHB6tLSzgMD4QAA4AAA4AAA3wAA3wAA3gAA3gAA0wAAvAAAsAAAugAA0wAAzgEB6cDA\
            8tHR1gIC4AAA4AAA3wAA3gAA3gAA3QAA3QAA3AAA2gAA2gAA2AAA1wAAzAEB6MDA8dHR1gIC4QkA5SYA5jIA5CkA4BQA3AEA2wAA2gAA2QAA2AAA1wAA1gAAzQsB6svA\
            9N/R65IC/s0A/88A/88A/84A/8wA/cIA+KMA84gA73MA7GcA7nAA84wA8LEB8OPA9+7Q8sYC/88A/84A/80A/8wA/8sA/8kA/8gA/8cA/8UA/8QA/8IA/8EA8bYB8OPA\
            9+7Q8cQC88UB7L0C6boC6roC770B9sEB/sUA/8UA/8MA/8IA/8AA/78A560B7+LA+PDY5Mts8ua8+PPk+vbw+PPl9OrL7d2q5c6F4sJh4btH37Y637hG3sBu6dy5/v79\
            ////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
            """),
        ("blobmoji-2", 4154, """
            ////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////\
            ////////////////////////////////////////////////////////////////////6evvepO7ZYKy13uKSmujhY2y3rS87u7u9PT0+Pj4+vr6+Pj48vLy5OTl5eft\
            5+HopnaW36i4nK7Q4WB0lH2l2Ka3ZX+0YH+xSGqiPmCaqrbLQl+YNFWUPVqW1drk4eTtknGX2m+F31Rp1ytF3Uxi4GJ1y2qCuMLatsTcwM3aapaPfqKewszgucPV0dbh\
            8tre0GB24Zqq2pip3lRo3bbFz4GWrWeIPV2dUG+pZpOHUZVXQoFYYXuoSGKY4uXq3eLrbn6tqnqcO16h31tuH0WTtZy3el+Po7PRiZzDRnh2OoY7bJWIdYq1dIauyM7b\
            7O3xso2mi6HIucbeVmaeorLRmanMmZO2hZe/m6vMp8C6T25wmrausL3RnanD3eDm5envVXapTXGrSWyoxM/iXnuwTmyngJW/S2eiRGGdSGOZtaycVGqYME2ML0mE2Nzj\
            6+7xe5O6fZbAgpjBMlaabYW1fJG7SWWgwcvesr3WtLbDvVgVp4iBsbvSrLXJy9Db2d/omarHqrrVoLHQnq7OsLzWo7HPwMreRGCaX3aoZ3qobm+Ef4yscIKsYHKc4OLn\
            7u/yPV2YLlCRO1iSdIatNVGLOlWPPViSiJm9a3+sZnqouqmpZ3mlWWycXGyUy9Da4ubt0dXc7e7w7vD0/Pz89PX36evu7e3tm6W8qrHDqLDBWmGBqK/Aub7JwcbT////\
            ////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
            """),
        ("blobmoji-2", 2591, """
            ////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////\
            /////////////////////f39r52XdldMdFVKqZaP+/v6////////////////////////////////////////wrSwbUxBbUxBbUxBbUxBuamk////////////////////\
            ////////////////////pI+IbUxBi2Q526cjgl07nIV+////////////////////////////////////////qJSLw5Yp2aoi4a8h1KUkpo9/////////////////////\
            ////////////////////rZuU6bIf6LAd568d8Lcep5KJ////////////////////////////////////////uamkkGk32aQe2aMelm42rpyW////////////////////\
            ////////////////////zJrZlhfFwkx7xVJylxbIwonQ////////////////////////////////////+/X/rQ7/qAD/qAD/qAD/qAD/qwj/+Ov/////////////////\
            ////////////////7Mf/ngDwqAD/qAD/qAD/qAD/ngDw5rf/////////////////////////////////2I7/kwDfowD4nQDunQDuogD2kwDf037/////////////////\
            ////////////////yF//kgDepwD9qAD/qAD/pwD9kgDew07/////////////////////////////////1HzspBnLqAD/qAD/qAD/qAD/ohTQ0HHn////////////////\
            /////////////////vfh02aOqAD/qAD/qAD/qAD/zlqa/vPV////////////////////////////////////8MXBujT/uTP/uTP/ujT/67jB////////////////////
            """),
        ("fluent-flat", 1851, """
            ////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////\
            //////////////////bo/9WP/8BZ/7dA/7c//79X/9OL//Xk/////////////////////////////+W6/7Q4/7Y9/7Av/7Au/7Au/7Au/7Y9/7M2/+Gw////////////\
            /////////+7R/7dB7dq/kISIvKWO/7Y//7Q6w6qOjoGG6NfB/7hE/+rG/////////////////8Je/9WQkoaLQCoyQiw088qJ+86ERTA4QCoyhnl+/9qe/71S///+////\
            //////bm/7Au/9OLvre6Qi01ZlVb/NOP/9CDcGBmQSszs6uu/9mZ/7Au//HZ/////////+e//7Au/7M3/9WP9L5q/dKN/7Q6/7M1/tON875p/9WP/7U8/7Au/+Ky////\
            /////+Kz/7Au/asx8amA/teb/teb/teb/teb/teb/teb87KF+6Yz/7Au/92m/////////+fA/7Au/68uxDaCxkCUxkCUxkCUxkCUxkCUxkCUwjOH/aww/7Au/+Kz////\
            //////bo/7Au/7Au2Fxdux2Aux2Aux2Aux2Aux2Aux2A1FNi/7Au/7Au//Lc/////////////8Rj/7Au+6czyTpwux2Aux2Aux2Aux2AxjVz+aM1/7Au/79V////////\
            /////////+/W/7I0/7Au/q0w53xL2V1c2F1d5XhN/asx/7Au/7Ex/+zL/////////////////////+nE/7U8/7Au/7Au/7Au/7Au/7Au/7Au/7Q5/+W6////////////\
            //////////////////nv/9ma/8Rj/7tK/7pJ/8Nh/9eV//fr////////////////////////////////////////////////////////////////////////////////
            """),
        ("fluent-flat", 1573, """
            ////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////\
            ////////////7Ozs2NjY7u7u////////////////////////////////////////////////9PT019fX09PT3t7e////////////////////////////////////////\
            ////9PT009PT09PT09PT5eXl////////////////////////////////////////////9fX109PT1NTU1NTU08/M47qS893I////////////////////////////////\
            ////////+Pj4+fn58fHw05tk04g+1IpC7c+y+vHo9+ve/fn1/////////////////////////////////v381pBL04g+04g+04g+04g+04g+zoZF5LaJ/fr2////////\
            ////////////////////9eTU1Y1H04g+04g+04g+04g+vHhI0oc+4Kp2////////////////////////////////5rqQ04g+04g+04g+z4VAzINBy4JBz4VA9OPR////\
            ////////////////////////5ryT04g+04g+04g+0oc/0IY/tHJMvXlH68mn////////////////////////////6MGa04g+04g+04g+04g+04g+yoJCzoVA7c2u////\
            ////////////////////////9eTT04g+04g+04g+04g+04g+04g+1IpA+e7k////////////////////////////////5bqP04g+04g+04g+04g+04g+6sek////////\
            ///////////////////////////////+7tG03KJo2JVU36hx8dnC////////////////////////////////////////////////////////////////////////////
            """),
        ("fluent-flat", 1594, """
            ////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////\
            /////////////////uDf+m5s+UJA+D48+D48+D48+UE/+mln/tnZ/////////////////////v7+9/Pz9HFw9F1b82hn819d9FpY82dl82Jh9khH+D48/ufn////////\
            ////////9PT05ubm5ubm5ubm5ubm5ubm5ubm5ubm5ubm6r+/+DEv+5aV////////////////+/v75ubm79mj79uo79ys8dmc8dme7d2z8dme5K+t+DEv+4B/////////\
            ////////////5ubm7tif6+DH9tN4/8g999J16+DG89eQ36ii+DEv+4B//////////////////uGW5c2P+NR40Kpt+cZN/8g998VO0q1w/9Jh38ic+34e+4B/////////\
            /////////cMs5cmB89GAmncu67dL86MU5rNJnHgv/dNr38yd/bsR+4V+/////////////////uOe5c6T+MpV+8E3+8A27ZMB+rww+b40/8g939Cp+34k+4B/////////\
            ////////////5OTk79GF9tN56eDM5dnO6ODQ9dSD9dF13t7e+nJx+4B/////////////////////4eHh2NjY39/fyamzqD1iv4qc3t7e2tra2tra9svK9LW0////////\
            ////////////3t7e09PT09PT09PT09PT09PT09PT09PT19fX6+vr6Ojo////////////////////6enp09PT09PT09PT09PT09PT09PT09PT4uLi/Pz8+/v7////////\
            /////////////v7+4+Pj1NTU09PT09PT09PT09PT39/f+/v7/////////////////////////////////////Pz89PT08PDw8/Pz+/v7////////////////////////
            """),
    ]
    #endif
}
