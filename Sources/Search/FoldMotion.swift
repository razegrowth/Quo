import SwiftUI

// A tab group or a pin folder opening and closing in the column: its rows
// come out from under its heading and go back there, cut off at the edge
// of whatever is under them as that edge moves, while the fold mark turns.
//
// SwiftUI moves the rows that stay by itself. The ones that come or go it
// only fades, whole and in place, so for a moment they lay under the rows
// sliding over them. Which edge cuts each one, and how far that edge goes,
// is worked out here from the lines before and after.

extension Browser {
    /// A fold, moved in the column. The strip across the top, and a Mac set
    /// to reduce motion, change at once.
    func folding(_ change: () -> Void) {
        guard prefs.sidebar else { return change() }
        withAnimation(Motion.glide, change)
    }
}

/// What the last fold did to each line that came or went. A box outside
/// SwiftUI's state, written as the column is drawn: a row that is leaving is
/// no longer drawn by it, and still has to learn where its edge is.
final class FoldSpans: @unchecked Sendable {
    /// `tail`: from the line's top down to the first line under it that
    /// stays. `shift`: how far that line moves.
    struct Span: Equatable {
        var tail: CGFloat
        var shift: CGFloat
    }
    struct Line: Equatable {
        let id: UUID
        let step: CGFloat
    }

    private(set) var spans: [UUID: Span] = [:]
    private var lines: [Line] = []
    private var folded: Set<UUID> = []
    /// Until when the last fold is moving.
    private(set) var movingUntil = Date.distantPast

    /// The lines as they are about to be drawn, and which headings are folded.
    func note(_ now: [Line], folded nowFolded: Set<UUID>) {
        guard now != lines || nowFolded != folded else { return }
        let before = lines, toggled = folded.symmetricDifference(nowFolded)
        lines = now
        folded = nowFolded
        let old = Set(before.map(\.id)), new = Set(now.map(\.id))
        let changed = old.symmetricDifference(new)
        for id in changed { spans[id] = nil }
        // A fold: a heading there before and after, and lines that all came
        // or all went. Anything else (a tab closed, another space) fades.
        guard toggled.contains(where: { old.contains($0) && new.contains($0) }) else { return }
        if Motion.glide != nil { movingUntil = Date().addingTimeInterval(0.42) }
        guard old.isSubset(of: new) || new.isSubset(of: old) else { return }
        for (id, span) in Self.spans(in: old.count > new.count ? before : now, moving: changed) { spans[id] = span }
    }

    /// `lines` with all of them there, `moving` the ones that come or go.
    static func spans(in lines: [Line], moving: Set<UUID>) -> [UUID: Span] {
        var out: [UUID: Span] = [:]
        // From the last line up: the edge under each run of moving lines
        // goes as far as every moving line over it is tall.
        var shift = lines.filter { moving.contains($0.id) }.reduce(0) { $0 + $1.step }
        var tail: CGFloat = 0
        var edge: CGFloat = 0
        for line in lines.reversed() {
            guard moving.contains(line.id) else { tail = 0; continue }
            if tail == 0 { edge = shift }
            tail += line.step
            shift -= line.step
            out[line.id] = Span(tail: tail, shift: edge)
        }
        return out
    }
}

/// A row with everything under its moving edge cut away. Whole while nothing
/// moves, and well outside its own bounds: a row carried by hand is drawn
/// far from its place.
private struct FoldEdge: Shape {
    /// 0 in its place, 1 gone.
    var gone: CGFloat
    let id: UUID
    /// How far under the line's top this view starts.
    let lead: CGFloat
    let spans: FoldSpans

    var animatableData: CGFloat {
        get { gone }
        set { gone = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let far: CGFloat = 20_000
        guard gone > 0, let span = spans.spans[id] else { return Path(rect.insetBy(dx: -far, dy: -far)) }
        let edge = span.tail - lead - gone * span.shift
        if Store.testing { FoldTrace.note(id, gone: gone, edge: edge) }
        return Path(CGRect(x: rect.minX - 40, y: rect.minY - 40, width: rect.width + 80, height: max(0, edge + 40)))
    }
}

private struct FoldAway: ViewModifier {
    let gone: CGFloat
    let id: UUID
    let lead: CGFloat
    let spans: FoldSpans

    func body(content: Content) -> some View {
        content
            .clipShape(FoldEdge(gone: gone, id: id, lead: lead, spans: spans))
            .opacity(1 - gone)
    }
}

extension AnyTransition {
    /// How a line of the column comes and goes: out from under its heading
    /// in a fold, a plain fade otherwise.
    static func fold(_ id: UUID, lead: CGFloat = 0, in spans: FoldSpans) -> AnyTransition {
        .modifier(active: FoldAway(gone: 1, id: id, lead: lead, spans: spans),
                  identity: FoldAway(gone: 0, id: id, lead: lead, spans: spans))
    }
}

/// The edges as drawn, frame by frame, for the bench (`foldframes`). Test runs only.
enum FoldTrace {
    nonisolated(unsafe) static var frames: [(id: UUID, gone: CGFloat, edge: CGFloat)] = []
    static func note(_ id: UUID, gone: CGFloat, edge: CGFloat) {
        if frames.count < 5000 { frames.append((id, gone, edge)) }
    }
}
