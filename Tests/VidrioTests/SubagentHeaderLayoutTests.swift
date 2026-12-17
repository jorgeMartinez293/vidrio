import Testing
import Foundation
@testable import Vidrio

struct SubagentHeaderLayoutTests {
    private func layout(_ width: CGFloat, _ height: CGFloat) -> HeaderLayout {
        HeaderLayout.compute(paneWidth: width, paneHeight: height, charWidth: 8, lineHeight: 16)
    }

    @Test func testRoomyPaneShowsEverything() {
        let l = layout(800, 600)
        #expect(l == HeaderLayout(showSprite: true, spriteScale: 6, rightLines: 4))
    }

    @Test func testNarrowPaneHidesSprite() {
        #expect(layout(200, 600).showSprite == false)
        #expect(layout(800, 600).showSprite == true)
    }

    @Test func testShortPaneDropsLines() {
        #expect(layout(800, 240).rightLines == 4)
        let tiny = layout(800, 100)
        #expect(tiny.rightLines == 2)
    }

    @Test func testBottomGapIsTwoRows() {
        let l = layout(800, 600)
        #expect(l.height(lineHeight: 16) == CGFloat(100))
    }

    @Test func testZeroSizeDoesNotCrash() {
        let l = layout(0, 0)
        #expect(l.spriteScale >= 1)
        #expect(l.showSprite == false)
        #expect(l.rightLines == 2)
        #expect(HeaderLayout.compute(paneWidth: 0, paneHeight: 0, charWidth: 0, lineHeight: 0).spriteScale >= 1)
    }

    @Test func testFormats() {
        #expect(SubagentHeaderView.tokens(999) == "999")
        #expect(SubagentHeaderView.tokens(24_130) == "24.1k")
        var status = SubagentStatus()
        #expect(SubagentHeaderView.elapsed(status) == "0:00")
        status.startedAt = Date(timeIntervalSince1970: 0)
        status.finishedAt = Date(timeIntervalSince1970: 125)
        #expect(SubagentHeaderView.elapsed(status) == "2:05")
    }
}
