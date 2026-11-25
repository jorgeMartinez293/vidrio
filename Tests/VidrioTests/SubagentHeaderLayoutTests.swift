import Testing
import Foundation
@testable import Vidrio

struct SubagentHeaderLayoutTests {
    private func layout(_ width: CGFloat, _ height: CGFloat, prompt: Int = 2) -> HeaderLayout {
        HeaderLayout.compute(paneWidth: width, paneHeight: height, charWidth: 8, lineHeight: 16, promptWrappedLines: prompt)
    }

    @Test func testRoomyPaneShowsEverything() {
        let l = layout(800, 600)
        #expect(l == HeaderLayout(showSprite: true, spriteScale: 8, rightLines: 4, promptLines: 2))
    }

    @Test func testNarrowPaneHidesSprite() {
        #expect(layout(200, 600).showSprite == false)
        #expect(layout(800, 600).showSprite == true)
    }

    @Test func testPromptCapsAtThreeLines() {
        #expect(layout(800, 600, prompt: 7).promptLines == 3)
        #expect(layout(800, 600, prompt: 0).promptLines == 0)
    }

    @Test func testShortPaneShrinksPromptThenLines() {
        let short = layout(800, 160)
        #expect(short.promptLines == 1)
        #expect(short.height(lineHeight: 16) <= 80)
        let tiny = layout(800, 100)
        #expect(tiny.rightLines == 2)
        #expect(tiny.height(lineHeight: 16) <= 50)
    }

    @Test func testZeroSizeDoesNotCrash() {
        let l = layout(0, 0, prompt: 5)
        #expect(l.spriteScale >= 1)
        #expect(l.showSprite == false)
        #expect(l.rightLines == 2 && l.promptLines == 0)
        #expect(HeaderLayout.compute(paneWidth: 0, paneHeight: 0, charWidth: 0, lineHeight: 0, promptWrappedLines: 0).spriteScale >= 1)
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
