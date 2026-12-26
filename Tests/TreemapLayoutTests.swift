import CoreGraphics
import Testing

struct TreemapLayoutTests {
    private let bounds = CGRect(x: 10, y: 20, width: 600, height: 400)

    @Test func areasAreProportionalAndFillBounds() {
        let sizes: [Double] = [6, 6, 4, 3, 2, 2, 1]
        let rects = TreemapLayout.rects(for: sizes, in: bounds)
        for (size, rect) in zip(sizes, rects) {
            #expect(abs(rect.width * rect.height - size / 24 * 240_000) < 0.01)
            #expect(bounds.insetBy(dx: -0.01, dy: -0.01).contains(rect))
        }
    }

    @Test func rectsDoNotOverlap() {
        let rects = TreemapLayout.rects(for: (1...60).reversed().map(Double.init), in: bounds)
        for i in rects.indices {
            for j in rects.indices where j > i {
                let common = rects[i].intersection(rects[j])
                #expect(common.isNull || common.width * common.height < 0.01)
            }
        }
    }

    @Test func equalSizesAreNotThinStrips() {
        for rect in TreemapLayout.rects(for: Array(repeating: 1, count: 12), in: bounds) {
            #expect(max(rect.width / rect.height, rect.height / rect.width) < 2)
        }
    }

    @Test func emptyAndZeroInputsAreSafe() {
        #expect(TreemapLayout.rects(for: [], in: bounds).isEmpty)
        #expect(TreemapLayout.rects(for: [0, 0], in: bounds) == [.zero, .zero])
        #expect(TreemapLayout.rects(for: [1, 2], in: .zero) == [.zero, .zero])
        #expect(TreemapLayout.rects(for: [5, 1, 0], in: bounds).count == 3)
    }
}
