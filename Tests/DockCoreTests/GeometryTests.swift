import CoreGraphics
import XCTest
@testable import DockCore

final class GeometryTests: XCTestCase {
    // A real desk: a laptop, a display to its right, and an ultrawide above that partly overlaps it.
    let macBook = Display(key: "MB", name: "MacBook", bounds: CGRect(x: 0, y: 0, width: 1470, height: 956))
    let side = Display(key: "22", name: "2260W", bounds: CGRect(x: 1470, y: -705, width: 1920, height: 1080))
    let wide = Display(key: "LG", name: "LG", bounds: CGRect(x: -1090, y: -1080, width: 2560, height: 1080))
    var desk: [Display] { [macBook, side, wide] }

    func testConfigurationKeyIgnoresOrderButNotMembers() {
        XCTAssertEqual(configurationKey(desk), configurationKey(desk.reversed()))
        XCTAssertNotEqual(configurationKey(desk), configurationKey([side, wide]))
    }

    func testPartlyCoveredEdgeKeepsOnlyFreePart() {
        XCTAssertEqual(freeBottomZones(of: wide, among: desk), [EdgeZone(minX: -1090, maxX: 0, bottom: 0)])
        XCTAssertEqual(freeBottomZones(of: side, among: desk), [EdgeZone(minX: 1470, maxX: 3390, bottom: 375)])
    }

    func testFullyCoveredEdgeHasNoZones() {
        let top = Display(key: "T", name: "Top", bounds: CGRect(x: 200, y: -1080, width: 1000, height: 1080))
        XCTAssertEqual(freeBottomZones(of: top, among: [macBook, top]), [])
        XCTAssertNil(summonPoint(for: top, among: [macBook, top]))
    }

    func testGapBetweenTwoDisplaysBelow() {
        let left = Display(key: "L", name: "L", bounds: CGRect(x: 0, y: 1000, width: 400, height: 500))
        let right = Display(key: "R", name: "R", bounds: CGRect(x: 600, y: 1000, width: 400, height: 500))
        let top = Display(key: "T", name: "T", bounds: CGRect(x: 0, y: 0, width: 1000, height: 1000))
        XCTAssertEqual(freeBottomZones(of: top, among: [right, top, left]), [EdgeZone(minX: 400, maxX: 600, bottom: 1000)])
    }

    func testNothingIsGuardedWithoutAChoiceOrWithOneDisplay() {
        XCTAssertEqual(guardedZones(displays: [macBook], chosen: "MB"), [])
        XCTAssertEqual(guardedZones(displays: desk, chosen: nil), [])
        XCTAssertEqual(guardedZones(displays: desk, chosen: "gone"), [])
    }

    func testChosenDisplayIsNeverGuarded() {
        let zones = guardedZones(displays: desk, chosen: "MB")
        XCTAssertEqual(zones.count, 2)
        XCTAssertEqual(judge(CGPoint(x: 700, y: 955), zones: zones), .away)
    }

    func testPointerIsHeldAboveTheStripAtTheEdge() {
        let zones = guardedZones(displays: desk, chosen: "MB")
        XCTAssertEqual(judge(CGPoint(x: 2000, y: 374), zones: zones), .hold(y: 369))
        XCTAssertEqual(judge(CGPoint(x: -500, y: -1), zones: zones), .hold(y: -6))
        XCTAssertGreaterThan(EdgeZone.margin, EdgeZone.stripHeight)
        // The corrected position itself must not be corrected again.
        XCTAssertEqual(judge(CGPoint(x: 2000, y: 369), zones: zones), .near)
    }

    func testPassageDownToTheDisplayBelowStaysOpen() {
        let zones = guardedZones(displays: desk, chosen: "MB")
        XCTAssertEqual(judge(CGPoint(x: 700, y: -1), zones: zones), .away)
        XCTAssertEqual(judge(CGPoint(x: 0, y: -1), zones: zones), .away)
    }

    func testGuardSleepsAwayFromTheEdge() {
        let zones = guardedZones(displays: desk, chosen: "MB")
        XCTAssertEqual(judge(CGPoint(x: 2000, y: 330), zones: zones), .near)
        XCTAssertEqual(judge(CGPoint(x: 2000, y: 300), zones: zones), .away)
    }

    func testSummonPointIsOnTheFreeEdgeAndOffTheCorner() {
        XCTAssertEqual(summonPoint(for: wide, among: desk), CGPoint(x: -890, y: -1))
        XCTAssertEqual(summonPoint(for: macBook, among: desk), CGPoint(x: 200, y: 955))
    }

    func testIdenticalDisplaysAreNumberedFromLeftToRight() {
        let right = Display(key: "K", name: "Studio", bounds: CGRect(x: 100, y: 0, width: 100, height: 100))
        let left = Display(key: "K", name: "Studio", bounds: CGRect(x: 0, y: 0, width: 100, height: 100))
        let result = distinguished([right, left])
        XCTAssertEqual(result.map(\.name), ["Studio (2)", "Studio (1)"])
        XCTAssertEqual(result.map(\.key), ["K#2", "K#1"])
        XCTAssertEqual(distinguished(desk), desk)
    }
}
