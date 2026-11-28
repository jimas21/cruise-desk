import XCTest
@testable import DealDesk

/// 1.6.1: every sort, filter and search default works for any cruise line. Nothing narrows to Royal Caribbean on
/// its own, a deal with unknown facts sorts last instead of vanishing, and the class filter offers each line's own
/// classes.
@MainActor
final class LineAgnosticTests: XCTestCase {
    private func deal(_ id: String, line: String?, ship: String, cls: String? = nil, score: Int? = nil,
                      pct: Int? = nil, pricePP: Int? = 1200, sail: String = "2027-06-01") -> Deal {
        var d = DealData()
        d.kind = "fits"
        d.line = line
        d.ship = ship
        d.shipClass = cls
        d.score = score
        d.pctUnderTypical = pct
        d.pricePP = pricePP
        d.sailDate = sail
        d.nights = 7
        d.cabin = "balcony"
        return Deal(id: id, data: d)
    }

    private var royal: Deal { deal("royal", line: "Royal Caribbean", ship: "Icon of the Seas", cls: "icon", score: 80, pct: 25) }
    private var ncl: Deal { deal("ncl", line: "Norwegian", ship: "Norwegian Mystery", cls: "breakaway", score: 60) }
    private var bare: Deal { deal("bare", line: "MSC", ship: "MSC Mystery", pricePP: nil) }

    func testUnsavedLinesNeverNarrowToRoyal() {
        let trip = TripPrefs()
        XCTAssertNil(trip.lines)
        XCTAssertEqual(trip.effectiveLines, [])
        XCTAssertTrue(trip.includesRoyal)
        XCTAssertEqual(trip.linesSummary, "Any line")
        for deal in [royal, ncl, bare] {
            XCTAssertFalse(TripCheck.evaluate(deal, trip).reasons.contains(deal.line), "\(deal.line) is not ruled out")
        }
        var picked = TripPrefs()
        picked.lines = ["Norwegian"]
        XCTAssertEqual(TripCheck.evaluate(royal, picked).reasons.first, "Royal Caribbean")
        XCTAssertFalse(TripCheck.evaluate(ncl, picked).reasons.contains("Norwegian"))
    }

    func testTheRoyalOnlyBannerIsGone() {
        let store = Store.previewV5()
        XCTAssertNil(store.trip?.lines)
        XCTAssertFalse(store.showsDefaultLinesBanner)
    }

    func testNoFiltersShowEveryLineAndUnknownFactsStay() {
        let filters = DealFilters()
        XCTAssertFalse(filters.isActive)
        XCTAssertTrue([royal, ncl, bare].allSatisfy { filters.matches($0) })
        XCTAssertTrue(ScoreFloor.passes(bare, 70), "a deal with no score is never failed for the floor")
        XCTAssertTrue(DealType.matches(bare, picked: [], fits: false, minPctUnder: 15))
    }

    func testEverySortPutsUnknownLastNeverFirst() {
        let deals = [bare, ncl, royal]
        func ids(_ sort: DealSort, adj: ((Deal) -> Int)? = nil) -> [String] {
            DealOrder.sorted(deals, by: sort, fitAdj: adj).map { $0.id }
        }
        XCTAssertEqual(ids(.score), ["royal", "ncl", "bare"])
        XCTAssertEqual(ids(.under).first, "royal")
        XCTAssertEqual(ids(.under).last, "bare", "no pct sorts last but stays")
        XCTAssertEqual(ids(.total).last, "bare", "no price sorts last")
        XCTAssertEqual(Set(ids(.soonest)), ["royal", "ncl", "bare"])
        // Port fit may add up to 15 points; an unknown score still never outranks a known one.
        let boosted = ids(.score, adj: { $0.id == "bare" ? 15 : 0 })
        XCTAssertEqual(boosted.last, "bare")
        XCTAssertEqual(boosted.count, 3)
    }

    func testTheClassFilterOffersEachLinesOwnClasses() throws {
        let catalog = Samples.catalog
        let edge = try XCTUnwrap(catalog.classGroups(line: "Celebrity").first)
        XCTAssertEqual(edge.filterKey, "celebrity/edge")
        let celebrity = Deal(id: "c", data: Samples.celebrity)
        XCTAssertEqual(celebrity.classFilterKey, "celebrity/edge")
        XCTAssertEqual(royal.classFilterKey, "icon")
        XCTAssertEqual(ncl.classFilterKey, "norwegian/breakaway")
        XCTAssertNil(bare.classFilterKey)

        var filters = DealFilters()
        filters.shipClasses = ["norwegian/breakaway"]
        XCTAssertEqual([royal, ncl, bare, celebrity].filter { filters.matches($0) }.map { $0.id }, ["ncl"])
        filters.shipClasses = ["icon", "celebrity/edge"]
        XCTAssertEqual([royal, ncl, bare, celebrity].filter { filters.matches($0) }.map { $0.id }, ["royal", "c"])
        XCTAssertEqual(filters.summary, "Icon, Edge")
        XCTAssertEqual(DealFilters.decode(filters.encoded()), filters)
    }

    func testClassKeysBelongToTheirLine() {
        XCTAssertEqual(DealFilters.classNames(["oasis", "norwegian/breakaway"]), ["Oasis", "Breakaway"])
        let lines = ["Royal Caribbean", "Norwegian", "Holland America"]
        XCTAssertEqual(FilterSheet.lineOfClassKey("oasis", known: lines), "Royal Caribbean")
        XCTAssertEqual(FilterSheet.lineOfClassKey("holland-america/pinnacle", known: lines), "Holland America")
        XCTAssertNil(FilterSheet.lineOfClassKey("disney/wish", known: lines))
    }
}
