import CoreGraphics

/// Pure geometry for tiling N panes into columns, like a tiling window
/// manager: each column splits its own height evenly between the panes it
/// holds, so a column with fewer panes keeps them taller instead of an odd
/// pane out stretching across the whole width. New panes are placed so that
/// existing panes never move (see `appending`), and the focused pane's
/// column is widened and the pane itself made taller within that column so
/// it reads as "the big one".
enum GridLayout {
    /// Where a new pane's cell starts: `target`'s size, just past the window edge it
    /// lands against. The dimension the pane takes the smaller share of is the one
    /// it was split along (new column: horizontal, bottom of a column: vertical).
    /// Y grows upward (the grid view isn't flipped).
    static func offscreenStart(for target: CGRect, in bounds: CGRect) -> CGRect {
        // Empty bounds (hidden or not yet laid out grid) would divide by zero.
        guard bounds.width > 0, bounds.height > 0 else { return target }
        var start = target
        if target.width / bounds.width <= target.height / bounds.height {
            start.origin.x = target.midX >= bounds.midX ? bounds.maxX : bounds.minX - target.width
        } else {
            start.origin.y = target.midY >= bounds.midY ? bounds.maxY : bounds.minY - target.height
        }
        return start
    }

    struct Result {
        /// Pane frames, indexed the same as the input pane list, in
        /// `bounds`'s coordinate space (AppKit: origin bottom-left).
        let frames: [CGRect]
        /// Pane index -> column (0 = leftmost column).
        let columnOf: [Int]
        /// Pane index -> position within its column (0 = top).
        let rowOf: [Int]
        /// [column][row] -> pane index, leftmost column first, each column
        /// top to bottom. Columns may hold different numbers of panes.
        let indexAt: [[Int]]
    }

    enum Direction {
        case up, down, left, right
    }

    // MARK: - Placement

    /// The column a newly added pane goes into, given how many panes each
    /// existing column holds. Returns `columnCounts.count` when the pane
    /// should open a new column on the right.
    ///
    /// The grid keeps `ceil(sqrt(n))` columns, as square as the pane count
    /// allows: a new column opens only once there are fewer than that;
    /// otherwise the pane goes under the column with the fewest panes
    /// (leftmost on a tie). Either way nothing already placed moves.
    static func columnForNewPane(columnCounts: [Int]) -> Int {
        let newCount = columnCounts.reduce(0, +) + 1
        let targetColumns = Int(ceil(sqrt(Double(newCount))))
        guard columnCounts.count >= targetColumns,
              let fewest = columnCounts.min(),
              let column = columnCounts.firstIndex(of: fewest) else {
            return columnCounts.count
        }
        return column
    }

    /// `columns` with pane `index` placed per `columnForNewPane`, at the
    /// bottom of its column.
    static func appending(_ index: Int, to columns: [[Int]]) -> [[Int]] {
        var columns = columns
        let column = columnForNewPane(columnCounts: columns.map(\.count))
        if column == columns.count {
            columns.append([index])
        } else {
            columns[column].append(index)
        }
        return columns
    }

    /// `columns` with subagent pane `index` placed beside pane `parent`. Only
    /// side columns made up entirely of `parent`'s subagents (`isSibling`)
    /// count. Order: a new column right of the parent; the right column while
    /// it holds fewer than 3; a new column left of the parent; the left column
    /// while it holds fewer than 3; then whichever is shorter, right on ties.
    /// Falls back to `appending` if `parent` isn't placed.
    static func appending(
        _ index: Int, besideParent parent: Int, to columns: [[Int]], isSibling: (Int) -> Bool
    ) -> [[Int]] {
        guard let column = columns.firstIndex(where: { $0.contains(parent) }) else {
            return appending(index, to: columns)
        }
        var columns = columns
        func side(_ i: Int) -> Int? {
            columns.indices.contains(i) && columns[i].allSatisfy(isSibling) ? i : nil
        }
        let right = side(column + 1), left = side(column - 1)
        guard let r = right else {
            columns.insert([index], at: column + 1)
            return columns
        }
        if columns[r].count < 3 {
            columns[r].append(index)
        } else if let l = left {
            columns[columns[l].count < columns[r].count ? l : r].append(index)
        } else {
            columns.insert([index], at: column)
        }
        return columns
    }

    /// `columns` with panes `indices` placed one after another, exactly as
    /// if each had been added on its own — used when a whole window's panes
    /// are merged into another grid at once.
    static func appending(_ indices: Range<Int>, to columns: [[Int]]) -> [[Int]] {
        indices.reduce(columns) { appending($1, to: $0) }
    }

    /// Where a merge drops another grid's panes.
    enum MergePlacement: Equatable {
        /// As if each pane had been opened here, filling short columns.
        case fill
        /// The other grid's columns, as they were, left of this grid's.
        case left
        /// The other grid's columns, as they were, right of this grid's.
        case right
        /// Where the pointer dropped them (see `dropTarget`): its columns
        /// at that column boundary, or all its panes in order at that row.
        case at(DropTarget)
    }

    /// `columns` with another grid's panes merged in. The incoming panes
    /// take indices `first...` in reading order (column by column, each top
    /// to bottom), and `incomingColumnCounts` says how many of them each of
    /// their original columns held, so `.left` and `.right` can keep that
    /// shape.
    static func merging(
        incomingColumnCounts: [Int],
        startingAt first: Int,
        into columns: [[Int]],
        placement: MergePlacement
    ) -> [[Int]] {
        var next = first
        let incoming: [[Int]] = incomingColumnCounts.filter { $0 > 0 }.map { count in
            defer { next += count }
            return Array(next..<next + count)
        }
        switch placement {
        case .fill: return appending(first..<next, to: columns)
        case .left: return incoming + columns
        case .right: return columns + incoming
        case .at(.newColumn(let boundary)):
            let boundary = min(max(boundary, 0), columns.count)
            return Array(columns[..<boundary]) + incoming + Array(columns[boundary...])
        case .at(.row(let column, let row)):
            guard columns.indices.contains(column) else { return columns + incoming }
            var result = columns
            let row = min(max(row, 0), result[column].count)
            result[column].insert(contentsOf: first..<next, at: row)
            return result
        }
    }

    /// `columns` with pane `index` taken out — the panes around it keep
    /// their places, an emptied column disappears — and every higher pane
    /// index shifted down by one to match the pane list it was removed from.
    static func removing(_ index: Int, from columns: [[Int]]) -> [[Int]] {
        columns
            .map { column in
                column.filter { $0 != index }.map { $0 > index ? $0 - 1 : $0 }
            }
            .filter { !$0.isEmpty }
    }

    /// `columns` with panes `a` and `b` trading places — what dropping a
    /// dragged pane onto another does. Every column keeps its length, so
    /// nothing else moves.
    static func swapping(_ a: Int, _ b: Int, in columns: [[Int]]) -> [[Int]] {
        columns.map { column in
            column.map { $0 == a ? b : $0 == b ? a : $0 }
        }
    }

    // MARK: - Dropping

    /// Where a pane dropped into a grid goes, counted in the grid's columns
    /// as they are while it's dragged (the dragged pane, if it came from
    /// this grid, still in its own place).
    enum DropTarget: Equatable {
        /// A new column of its own at this column boundary: 0 is left of
        /// the leftmost column, `columns.count` right of the rightmost.
        case newColumn(at: Int)
        /// A row in `column`, inserted at position `at` (0 = top) among
        /// that column's panes.
        case row(column: Int, at: Int)
    }

    /// Share of a column's width, on each side, where a drop opens a new
    /// column beside it, and the most that share may span.
    static let columnBandFraction: CGFloat = 0.25
    static let maxColumnBand: CGFloat = 180

    /// Where a pane dragged over a grid laid out as `layout` lands with the
    /// pointer at `point`. Decided in two steps, mirroring the grid's own
    /// shape: first the column under the pointer (the nearest one when it
    /// sits in a gap), whose left and right bands, running its full
    /// height, open a new column on that side; anywhere else in the column,
    /// the pane under the pointer (or nearest) takes the dropped pane above
    /// it when the pointer is in its upper half and below it otherwise.
    ///
    /// `moving` is the dragged pane when it comes from this grid: hovering
    /// the middle of its own slot returns nil, meaning it stays put. The
    /// result is the raw zone under the pointer; `placing` may still turn
    /// it into the grid as it already was.
    static func dropTarget(at point: CGPoint, in layout: Result, moving: Int? = nil) -> DropTarget? {
        let columns = layout.indexAt
        guard !columns.isEmpty else { return .newColumn(at: 0) }

        func distance(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            value < low ? low - value : value > high ? value - high : 0
        }
        // Panes in a column all share its width, so its first pane's
        // horizontal extent is the column's.
        let spans = columns.map { (layout.frames[$0[0]].minX, layout.frames[$0[0]].maxX) }
        let column = spans.indices.min { a, b in
            distance(point.x, spans[a].0, spans[a].1) < distance(point.x, spans[b].0, spans[b].1)
        }!
        let (minX, maxX) = spans[column]
        let band = min((maxX - minX) * columnBandFraction, maxColumnBand)
        if point.x < minX + band { return .newColumn(at: column) }
        if point.x > maxX - band { return .newColumn(at: column + 1) }

        let rows = columns[column]
        let row = rows.indices.min { a, b in
            let fa = layout.frames[rows[a]], fb = layout.frames[rows[b]]
            return distance(point.y, fa.minY, fa.maxY) < distance(point.y, fb.minY, fb.maxY)
        }!
        if rows[row] == moving { return nil }
        // AppKit coordinates: larger y is higher up.
        return .row(column: column, at: point.y >= layout.frames[rows[row]].midY ? row : row + 1)
    }

    /// `columns` with pane `index` put at `target` (counted in `columns`
    /// as given). A pane already in the grid is lifted out of its old
    /// place first, and a column it leaves empty disappears; any other
    /// index is added as a new pane. Pane indices don't change.
    static func placing(_ index: Int, at target: DropTarget, in columns: [[Int]]) -> [[Int]] {
        // Insert a placeholder first so `target`'s positions still refer to
        // `columns` as given, then take the pane out of its old place.
        let placeholder = -1
        var result = columns
        switch target {
        case .newColumn(let boundary):
            result.insert([placeholder], at: min(max(boundary, 0), result.count))
        case .row(let column, let row):
            guard result.indices.contains(column) else { return columns }
            result[column].insert(placeholder, at: min(max(row, 0), result[column].count))
        }
        return result
            .map { $0.filter { $0 != index }.map { $0 == placeholder ? index : $0 } }
            .filter { !$0.isEmpty }
    }

    /// The columns panes `0..<count` end up in when added one at a time.
    static func columns(forCount count: Int) -> [[Int]] {
        appending(0..<max(count, 0), to: [])
    }

    // MARK: - Geometry

    /// - Parameters:
    ///   - columns: pane indices per column, leftmost first, each top to
    ///     bottom; together they must cover `0..<paneCount` exactly once.
    ///   - focusWeight: how many times wider the focused pane's column is
    ///     versus a normal one, and how many times taller the focused pane
    ///     is versus the other panes in its column.
    static func compute(
        columns: [[Int]],
        focusedIndex: Int,
        bounds: CGRect,
        spacing: CGFloat = 8,
        focusWeight: CGFloat = 1.7
    ) -> Result {
        let columns = columns.filter { !$0.isEmpty }
        let count = columns.reduce(0) { $0 + $1.count }
        guard count > 0 else {
            return Result(frames: [], columnOf: [], rowOf: [], indexAt: [])
        }
        let focusedIndex = max(0, min(focusedIndex, count - 1))

        var columnOf = [Int](repeating: 0, count: count)
        var rowOf = [Int](repeating: 0, count: count)
        for (c, column) in columns.enumerated() {
            for (r, idx) in column.enumerated() {
                columnOf[idx] = c
                rowOf[idx] = r
            }
        }
        let focusedColumn = columnOf[focusedIndex]

        var columnWeights = [CGFloat](repeating: 1, count: columns.count)
        columnWeights[focusedColumn] = focusWeight
        let totalColumnWeight = columnWeights.reduce(0, +)
        let availableWidth = max(bounds.width - spacing * CGFloat(columns.count + 1), 0)

        // Each column divides the full height between its own panes, so
        // columns of different lengths still all reach top and bottom.
        var frames = [CGRect](repeating: .zero, count: count)
        var x = bounds.minX + spacing
        for (c, column) in columns.enumerated() {
            let width = columnWeights[c] / totalColumnWeight * availableWidth
            var rowWeights = [CGFloat](repeating: 1, count: column.count)
            if c == focusedColumn {
                rowWeights[rowOf[focusedIndex]] = focusWeight
            }
            let totalRowWeight = rowWeights.reduce(0, +)
            let availableHeight = max(bounds.height - spacing * CGFloat(column.count + 1), 0)

            var y = bounds.maxY - spacing
            for (r, idx) in column.enumerated() {
                let height = rowWeights[r] / totalRowWeight * availableHeight
                frames[idx] = CGRect(x: x, y: y - height, width: width, height: height)
                y -= height + spacing
            }
            x += width + spacing
        }

        return Result(frames: frames, columnOf: columnOf, rowOf: rowOf, indexAt: columns)
    }

    /// The pane `offset` places away from `index` when all panes are read as one row,
    /// column by column, wrapping around at the ends.
    static func neighborInRow(of index: Int, offset: Int, columns: [[Int]]) -> Int {
        let order = columns.flatMap { $0 }
        guard let position = order.firstIndex(of: index) else { return index }
        let count = order.count
        return order[((position + offset) % count + count) % count]
    }

    /// The pane index that should gain focus moving `direction` from
    /// `index`, or `index` unchanged if there's nowhere to go that way.
    /// Up/down stay within the column; left/right land on the pane in the
    /// neighboring column whose vertical center is closest (upper one on a
    /// tie), since columns' rows don't line up.
    static func move(from index: Int, direction: Direction, layout: Result) -> Int {
        guard layout.columnOf.indices.contains(index) else { return index }
        let column = layout.columnOf[index]
        let row = layout.rowOf[index]

        switch direction {
        case .up:
            guard row > 0 else { return index }
            return layout.indexAt[column][row - 1]
        case .down:
            guard row + 1 < layout.indexAt[column].count else { return index }
            return layout.indexAt[column][row + 1]
        case .left, .right:
            let target = column + (direction == .left ? -1 : 1)
            guard layout.indexAt.indices.contains(target) else { return index }
            let midY = layout.frames[index].midY
            // `indexAt` lists each column top first, so `min(by:)` keeps the
            // upper pane when two are equally close.
            return layout.indexAt[target].min { a, b in
                abs(layout.frames[a].midY - midY) < abs(layout.frames[b].midY - midY)
            } ?? index
        }
    }
}
