import Testing
@testable import Vidrio

struct CrabSpriteTests {
    @Test func testTwelveNamedCrabs() {
        #expect(CrabSprites.all.map(\.name) == [
            "Alfred", "Fujur", "Jarvis", "TARS", "Watson", "Sancho",
            "Igor", "Samwise", "Passepartout", "Smithers", "Dobby", "Baymax",
        ])
        #expect(CrabSprites.all.map(\.number) == Array(1...12))
    }

    @Test func testFramesAreWellFormed() {
        for crab in CrabSprites.all {
            #expect(crab.frames.count >= 2, "\(crab.name)")
            for frame in crab.frames {
                #expect(frame.count == 10, "\(crab.name)")
                #expect(frame.allSatisfy { $0.count == 16 }, "\(crab.name)")
                #expect(frame.joined().allSatisfy { $0 == "." || crab.palette[$0] != nil }, "\(crab.name)")
            }
            #expect(!crab.sequence.isEmpty && crab.sequence.allSatisfy { crab.frames.indices.contains($0) }, "\(crab.name)")
        }
    }

    @Test func testImageSizeAndWrap() {
        let image = CrabSprites.crab(1).image(frame: 0)
        #expect(image.width == 16 && image.height == 10)
        #expect(CrabSprites.crab(13).number == 1)
        #expect(CrabSprites.crab(0).number == 12)
    }
}
