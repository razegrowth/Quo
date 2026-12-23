import XCTest
@testable import Search

/// Where each row of a folding group is cut, from the column's lines.
final class FoldSpansTests: XCTestCase {
    private let ids = (0..<6).map { _ in UUID() }
    private func lines(_ steps: [CGFloat]) -> [FoldSpans.Line] { zip(ids, steps).map { .init(id: $0, step: $1) } }

    func testOneRunSharesTheEdgeUnderIt() {
        // A heading, three rows of it, a loose tab.
        let spans = FoldSpans.spans(in: lines([28, 30, 30, 30, 30]), moving: Set(ids[1...3]))
        XCTAssertEqual(spans[ids[1]], .init(tail: 90, shift: 90))
        XCTAssertEqual(spans[ids[2]], .init(tail: 60, shift: 90))
        XCTAssertEqual(spans[ids[3]], .init(tail: 30, shift: 90))
        XCTAssertNil(spans[ids[0]])
        XCTAssertNil(spans[ids[4]])
    }

    func testARowThatStaysIsTheEdgeOfTheOnesOverIt() {
        // The tab in front stays: it goes up one row, what is under it three.
        let spans = FoldSpans.spans(in: lines([28, 30, 30, 30, 30, 30]), moving: [ids[1], ids[3], ids[4]])
        XCTAssertEqual(spans[ids[1]], .init(tail: 30, shift: 30))
        XCTAssertEqual(spans[ids[3]], .init(tail: 60, shift: 90))
        XCTAssertEqual(spans[ids[4]], .init(tail: 30, shift: 90))
    }

    func testOnlyAFoldMoves() {
        let box = FoldSpans(), all = lines([28, 30, 30, 30])
        box.note(all, folded: [])
        // A tab closed: no heading folded.
        box.note(Array(all.prefix(3)), folded: [])
        XCTAssertTrue(box.spans.isEmpty)
        box.note([all[0]], folded: [ids[0]])
        XCTAssertEqual(Set(box.spans.keys), Set(ids[1...2]))
        // Another space, with a folded group of its own.
        box.note([.init(id: UUID(), step: 28)], folded: [UUID()])
        XCTAssertFalse(box.spans.keys.contains(ids[0]))
    }
}
