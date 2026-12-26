import CoreGraphics

/// Treemap layout: the area of a rectangle is proportional to its size.
///
/// Squarified algorithm: fill a row along the short side while the rectangles keep getting closer to squares,
/// then start a new row in the remaining space. Thin strips are hard to compare by eye.
enum TreemapLayout {
    /// `sizes` must be in descending order.
    static func rects(for sizes: [Double], in bounds: CGRect) -> [CGRect] {
        let total = sizes.reduce(0, +)
        guard total > 0, bounds.width > 0, bounds.height > 0 else {
            return sizes.map { _ in .zero }
        }
        let scale = Double(bounds.width * bounds.height) / total
        let areas = sizes.map { $0 * scale }

        var result: [CGRect] = []
        var free = bounds
        var start = 0
        while start < areas.count {
            let side = Double(min(free.width, free.height))
            guard side > 0 else {
                // No space left because of rounding: only fractions of a pixel remain.
                result += areas[start...].map { _ in .zero }
                break
            }
            var end = start + 1
            var rowArea = areas[start]
            var ratio = worstRatio(largest: areas[start], smallest: areas[start], rowArea: rowArea, side: side)
            while end < areas.count {
                let newRatio = worstRatio(
                    largest: areas[start], smallest: areas[end], rowArea: rowArea + areas[end], side: side)
                if newRatio > ratio { break }
                rowArea += areas[end]
                ratio = newRatio
                end += 1
            }
            result += placeRow(areas[start..<end], rowArea: rowArea, in: &free)
            start = end
        }
        return result
    }

    /// How elongated the worst rectangle of a row is: 1 is a square, larger is worse.
    private static func worstRatio(largest: Double, smallest: Double, rowArea: Double, side: Double) -> Double {
        guard smallest > 0 else { return .infinity }
        let sideSquared = side * side
        let areaSquared = rowArea * rowArea
        return max(sideSquared * largest / areaSquared, areaSquared / (sideSquared * smallest))
    }

    /// Places a row along the short side and cuts it off the free space.
    private static func placeRow(_ areas: ArraySlice<Double>, rowArea: Double, in free: inout CGRect) -> [CGRect] {
        guard rowArea > 0 else { return areas.map { _ in .zero } }
        let isColumn = free.width >= free.height
        let side = isColumn ? free.height : free.width
        let thickness = min(CGFloat(rowArea) / side, isColumn ? free.width : free.height)

        var offset: CGFloat = 0
        let rects = areas.map { area in
            let length = side * CGFloat(area / rowArea)
            defer { offset += length }
            return isColumn
                ? CGRect(x: free.minX, y: free.minY + offset, width: thickness, height: length)
                : CGRect(x: free.minX + offset, y: free.minY, width: length, height: thickness)
        }
        free = isColumn
            ? CGRect(x: free.minX + thickness, y: free.minY, width: free.width - thickness, height: free.height)
            : CGRect(x: free.minX, y: free.minY + thickness, width: free.width, height: free.height - thickness)
        return rects
    }
}
