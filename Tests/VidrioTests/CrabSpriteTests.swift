import Testing
import CoreGraphics
import Foundation
@testable import Vidrio

struct CrabSpriteTests {
    private func pixels(_ image: CGImage) -> [UInt8] {
        var buffer = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(
            data: &buffer, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return buffer
    }

    private func blank(width: Int, height: Int) -> CGImage {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!.makeImage()!
    }

    @Test func testTwelveNamedCrabs() {
        #expect(CrabSprites.builtIn.map(\.name) == [
            "Alfred", "Fujur", "Jarvis", "TARS", "Watson", "Sancho",
            "Igor", "Samwise", "Passepartout", "Smithers", "Dobby", "Baymax",
        ])
        #expect(CrabSprites.builtIn.map(\.number) == Array(1...12))
    }

    @Test func testFramesAreWellFormed() {
        for crab in CrabSprites.builtIn {
            #expect(crab.frames.count >= 2, "\(crab.name)")
            #expect(crab.frames.allSatisfy { $0.width == 16 && $0.height == 10 }, "\(crab.name)")
            #expect(!crab.sequence.isEmpty && crab.sequence.allSatisfy { crab.frames.indices.contains($0) }, "\(crab.name)")
        }
    }

    @Test func testWraps() {
        #expect(CrabSprites.crab(13).number == 1)
        #expect(CrabSprites.crab(0).number == 12)
    }

    @Test func testDefaultSheetRoundTrips() throws {
        let sheet = CrabSprites.defaultSheet()
        #expect(sheet.width == 16 * 3 && sheet.height == 10 * 12)
        let loaded = try #require(CrabSprites.load(sheet: sheet))
        for (mine, theirs) in zip(loaded, CrabSprites.builtIn) {
            #expect(mine.name == theirs.name)
            #expect(mine.frames.count == theirs.frames.count, "\(mine.name)")
            #expect(zip(mine.frames, theirs.frames).allSatisfy { pixels($0) == pixels($1) }, "\(mine.name)")
        }
    }

    @Test func testSheetFileRoundTrips() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("crabs-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        try CrabSprites.writeDefaultSheet(to: url)
        #expect(CrabSprites.crab(2, sheetPath: url.path).frames.count == CrabSprites.builtIn[1].frames.count)
    }

    @Test func testRejectsBadSheets() {
        #expect(CrabSprites.load(sheet: blank(width: 20, height: 120)) == nil)
        #expect(CrabSprites.load(sheet: blank(width: 48, height: 100)) == nil)
        #expect(CrabSprites.crab(1, sheetPath: "/no/such/file.png").name == "Alfred")
    }

    @Test func testEmptyRowFallsBackAndSequenceFollowsFrames() throws {
        // Only frame 0 of crab 1 kept; every other cell is transparent.
        let source = CrabSprites.defaultSheet()
        let context = CGContext(
            data: nil, width: source.width, height: source.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
        context.clear(CGRect(x: 16, y: 0, width: source.width - 16, height: source.height))
        context.clear(CGRect(x: 0, y: 0, width: 16, height: source.height - 10)) // CG origin is bottom-left
        let loaded = try #require(CrabSprites.load(sheet: context.makeImage()!))
        #expect(loaded[0].frames.count == 1)
        #expect(loaded[0].sequence == [0])
        #expect(loaded[1].frames.count == CrabSprites.builtIn[1].frames.count) // empty row: built-in crab
    }

    @Test func testSequenceForFrameCounts() {
        #expect(CrabSprites.sequence(frameCount: 1) == [0])
        #expect(CrabSprites.sequence(frameCount: 2) == [0, 1, 0, 1, 0, 1, 0, 0])
        #expect(CrabSprites.sequence(frameCount: 4) == [0, 1, 0, 1, 0, 1, 0, 2, 0, 3])
    }
}
