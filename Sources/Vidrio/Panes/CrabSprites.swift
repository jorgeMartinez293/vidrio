import CoreGraphics
import Foundation
import ImageIO

/// A pixel-art crab for a subagent pane's header: 16x10 px frames.
struct CrabSprite {
    let number: Int
    let name: String
    /// Frame 0 is the resting frame.
    let frames: [CGImage]
    /// Frame indices played in a loop, one step per animation tick.
    let sequence: [Int]

    static let width = 16, height = 10
}

/// The eight subagent crabs, by number, cut from an embedded sprite sheet: one row per crab
/// (crab 1 on top), one 16x10 cell per frame, left to right; a fully transparent cell ends a
/// crab's frames. To change the art, decode `sheetBase64` to a PNG, edit it, and encode it back.
enum CrabSprites {
    static let count = 8

    static let names = ["Alfred", "Igor", "Jarvis", "Layton", "Watson", "Little John", "Passepartout", "Patrick"]

    /// Each crab's idle loop as 1-based frame numbers, one step every animation tick.
    /// Each loop ends on a rest-frame pause (frame 1), so the other frames come around less often.
    static let loops: [[Int]] = [
        [1, 3, 1, 3, 1, 2, 1, 1, 1, 1, 1, 1],
        [1, 2, 1, 2, 1, 3, 4, 5, 4, 5, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1],
        [1, 2],
        [1, 2, 1, 2, 1, 2, 1, 2, 3, 4, 5, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1],
        [1, 2, 1, 2, 1, 3, 1, 1, 1, 1, 1, 1],
        [1, 2, 1, 2, 1, 2, 3, 4, 3, 2, 5, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1],
        [1, 4, 1, 4, 1, 2, 1, 3, 1, 1, 1, 1, 1, 1, 1, 1],
        [1, 3, 1, 3, 1, 2, 1, 1, 1, 1, 1, 1],
    ]

    /// The crab a subagent type is named after, ignoring a plugin prefix and case:
    /// `crabs:little-john` is Little John. Nil for any other type.
    static func number(forAgentType type: String) -> Int? {
        let name = (type.split(separator: ":").last ?? "").replacingOccurrences(of: "-", with: " ")
        return names.firstIndex { $0.caseInsensitiveCompare(name) == .orderedSame }.map { $0 + 1 }
    }

    /// Wraps, so any number maps to a crab: 9 is 1, 0 is 8.
    static func crab(_ number: Int) -> CrabSprite {
        all[((number - 1) % count + count) % count]
    }

    static let all: [CrabSprite] = {
        let data = Data(base64Encoded: sheetBase64, options: .ignoreUnknownCharacters)!
        let source = CGImageSourceCreateWithData(data as CFData, nil)!
        return load(sheet: CGImageSourceCreateImageAtIndex(source, 0, nil)!)!
    }()

    /// Nil unless the sheet is 8 cells tall and a whole number of cells wide.
    static func load(sheet: CGImage) -> [CrabSprite]? {
        let w = CrabSprite.width, h = CrabSprite.height
        guard sheet.height == h * count, sheet.width >= w, sheet.width % w == 0 else { return nil }
        // Redrawn into known sRGB RGBA so cells can be checked for transparency byte by byte.
        var pixels = [UInt8](repeating: 0, count: sheet.width * sheet.height * 4)
        let context = CGContext(
            data: &pixels, width: sheet.width, height: sheet.height, bitsPerComponent: 8, bytesPerRow: sheet.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(sheet, in: CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height))
        guard let normalized = context.makeImage() else { return nil }

        func isEmpty(column: Int, row: Int) -> Bool {
            for y in row * h..<(row + 1) * h {
                for x in column * w..<(column + 1) * w where pixels[(y * sheet.width + x) * 4 + 3] != 0 { return false }
            }
            return true
        }
        return (0..<count).map { row in
            var frames: [CGImage] = []
            for column in 0..<sheet.width / w {
                guard !isEmpty(column: column, row: row),
                      let cell = normalized.cropping(to: CGRect(x: column * w, y: row * h, width: w, height: h))
                else { break }
                frames.append(cell)
            }
            return CrabSprite(number: row + 1, name: names[row], frames: frames, sequence: loops[row].map { $0 - 1 })
        }
    }

    private static let sheetBase64 = """
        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
        """
}
