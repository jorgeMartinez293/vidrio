import Testing
import CoreGraphics
@testable import Vidrio

struct CrabSpriteTests {
    @Test func testEightNamedCrabs() {
        #expect(CrabSprites.all.map(\.name) == [
            "Alfred", "Igor", "Jarvis", "Layton", "Watson", "Little John", "Passepartout", "Patrick",
        ])
        #expect(CrabSprites.all.map(\.number) == Array(1...8))
    }

    @Test func testFramesAndLoopsAreWellFormed() {
        #expect(CrabSprites.all.map(\.frames.count) == [3, 5, 2, 5, 3, 5, 4, 3])
        for crab in CrabSprites.all {
            #expect(crab.frames.allSatisfy { $0.width == 16 && $0.height == 10 }, "\(crab.name)")
            #expect(!crab.sequence.isEmpty && crab.sequence.allSatisfy { crab.frames.indices.contains($0) }, "\(crab.name)")
        }
    }

    @Test func testLoopsAreZeroBased() {
        #expect(CrabSprites.crab(1).sequence.prefix(6) == [0, 2, 0, 2, 0, 1])
        #expect(CrabSprites.crab(3).sequence == [0, 1])
    }

    @Test func testWraps() {
        #expect(CrabSprites.crab(9).number == 1)
        #expect(CrabSprites.crab(0).number == 8)
    }

    @Test func testRejectsBadSheets() {
        func blank(_ width: Int, _ height: Int) -> CGImage {
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!.makeImage()!
        }
        #expect(CrabSprites.load(sheet: blank(20, 80)) == nil)
        #expect(CrabSprites.load(sheet: blank(48, 70)) == nil)
    }
}
