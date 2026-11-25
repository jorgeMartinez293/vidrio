import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A pixel-art crab for a subagent pane's header: 16x10 px frames.
struct CrabSprite {
    let number: Int
    let name: String
    /// Frame 0 is the resting frame.
    let frames: [CGImage]
    /// Frame indices played in a loop, one step per animation tick.
    let sequence: [Int]

    static let width = 16, height = 10

    /// A built-in crab drawn from rows of palette characters (`.` transparent, palette sRGB 0xRRGGBB).
    init(number: Int, name: String, palette: [Character: UInt32], frames: [[String]], sequence: [Int]) {
        self.init(number: number, name: name, frames: frames.map { Self.render($0, palette: palette) }, sequence: sequence)
    }

    init(number: Int, name: String, frames: [CGImage], sequence: [Int]) {
        self.number = number
        self.name = name
        self.frames = frames
        self.sequence = sequence
    }

    private static func render(_ rows: [String], palette: [Character: UInt32]) -> CGImage {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for (y, row) in rows.enumerated() {
            for (x, character) in row.enumerated() {
                guard let rgb = palette[character] else { continue }
                let i = (y * width + x) * 4
                pixels[i] = UInt8(rgb >> 16 & 0xFF)
                pixels[i + 1] = UInt8(rgb >> 8 & 0xFF)
                pixels[i + 2] = UInt8(rgb & 0xFF)
                pixels[i + 3] = 0xFF
            }
        }
        return CrabSprites.context(width: width, height: height, data: &pixels).makeImage()!
    }
}

/// The twelve crabs, by number. Built in, or read from a sprite sheet PNG the user can edit:
/// one row per crab (12 rows, crab 1 on top), one 16x10 cell per frame, left to right. A fully
/// transparent cell ends a crab's frames; a fully transparent row keeps the built-in crab.
enum CrabSprites {
    static let count = 12

    /// Wraps, so any number maps to a crab: 13 is 1, 0 is 12. `sheetPath` is read on every
    /// call, so an edited sheet shows on the next subagent pane; unreadable means built in.
    static func crab(_ number: Int, sheetPath: String = "") -> CrabSprite {
        let index = ((number - 1) % count + count) % count
        let sheet = sheetPath.isEmpty ? nil : loadSheet(at: (sheetPath as NSString).expandingTildeInPath)
        return (sheet ?? builtIn)[index]
    }

    /// Idle loop: frame 1 three times, then each extra frame (a blink, say) once.
    static func sequence(frameCount: Int) -> [Int] {
        guard frameCount > 1 else { return [0] }
        let extras = (2..<max(2, frameCount)).flatMap { [$0, 0] }
        return [0, 1, 0, 1, 0, 1, 0] + (extras.isEmpty ? [0] : extras.dropLast())
    }

    static func loadSheet(at path: String) -> [CrabSprite]? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        return load(sheet: image)
    }

    /// Nil unless the sheet is 12 cells tall and a whole number of cells wide.
    static func load(sheet: CGImage) -> [CrabSprite]? {
        let w = CrabSprite.width, h = CrabSprite.height
        guard sheet.height == h * count, sheet.width >= w, sheet.width % w == 0 else { return nil }
        // Redrawn into known sRGB RGBA so cells can be checked for transparency byte by byte.
        var pixels = [UInt8](repeating: 0, count: sheet.width * sheet.height * 4)
        let context = Self.context(width: sheet.width, height: sheet.height, data: &pixels)
        context.draw(sheet, in: CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height))
        guard let normalized = context.makeImage() else { return nil }

        func isEmpty(column: Int, row: Int) -> Bool {
            for y in row * h..<(row + 1) * h {
                for x in column * w..<(column + 1) * w where pixels[(y * sheet.width + x) * 4 + 3] != 0 { return false }
            }
            return true
        }
        return builtIn.indices.map { row in
            var frames: [CGImage] = []
            for column in 0..<sheet.width / w {
                guard !isEmpty(column: column, row: row),
                      let cell = normalized.cropping(to: CGRect(x: column * w, y: row * h, width: w, height: h))
                else { break }
                frames.append(cell)
            }
            let crab = builtIn[row]
            return frames.isEmpty ? crab
                : CrabSprite(number: crab.number, name: crab.name, frames: frames, sequence: sequence(frameCount: frames.count))
        }
    }

    /// The built-in crabs as a sheet, the starting point for editing them.
    static func defaultSheet() -> CGImage {
        let w = CrabSprite.width, h = CrabSprite.height
        let columns = builtIn.map(\.frames.count).max() ?? 1
        var pixels = [UInt8](repeating: 0, count: columns * w * count * h * 4)
        let context = Self.context(width: columns * w, height: count * h, data: &pixels)
        for (row, crab) in builtIn.enumerated() {
            for (column, frame) in crab.frames.enumerated() {
                // CG's origin is bottom-left; row 0 goes on top.
                context.draw(frame, in: CGRect(x: column * w, y: (count - 1 - row) * h, width: w, height: h))
            }
        }
        return context.makeImage()!
    }

    static func writeDefaultSheet(to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, defaultSheet(), nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    fileprivate static func context(width: Int, height: Int, data: UnsafeMutableRawPointer) -> CGContext {
        CGContext(
            data: data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
    }

    static let builtIn: [CrabSprite] = [
        CrabSprite(
            number: 1, name: "Alfred",
            palette: ["o": 0xD97757, "d": 0xA05037, "k": 0x18181C, "w": 0xF0F0F0],
            frames: [
                [
                    "................",
                    ".o.o........o.o.",
                    ".ooo........ooo.",
                    "..o...w..w...o..",
                    "..o...o..o...o..",
                    "...oooooooooo...",
                    "..oooookkooooo..",
                    "..oooooooooooo..",
                    "..d.d.d..d.d.d..",
                    ".d.d.d....d.d.d.",
                ],
                [
                    ".o.o........o.o.",
                    ".ooo........ooo.",
                    "..o..........o..",
                    "..o...w..w...o..",
                    "...o..o..o..o...",
                    "...oooooooooo...",
                    "..oooookkooooo..",
                    "..oooooooooooo..",
                    "..d.d.d..d.d.d..",
                    ".d.d.d....d.d.d.",
                ],
                [
                    "................",
                    ".o.o........o.o.",
                    ".ooo........ooo.",
                    "..o...o..o...o..",
                    "..o...o..o...o..",
                    "...oooooooooo...",
                    "..oooookkooooo..",
                    "..oooooooooooo..",
                    "..d.d.d..d.d.d..",
                    ".d.d.d....d.d.d.",
                ],
            ],
            sequence: [0, 1, 0, 1, 0, 1, 0, 2]
        ),
        CrabSprite(
            number: 2, name: "Fujur",
            palette: ["c": 0xF0E8D7, "e": 0xD2C3AA, "p": 0xEB96A5, "o": 0xE1CDB9, "d": 0xC3B49B, "w": 0xF0F0F0, "k": 0x18181C],
            frames: [
                [
                    ".....cccccc.....",
                    "....ecccccce....",
                    ".o.oewkcckweo.o.",
                    ".ooo.cckkcc.ooo.",
                    "..o.pcpccpcp.o..",
                    "...cpcpccpcpc...",
                    "..cpcpcppcpcpc..",
                    "..cccccccccccc..",
                    "..d.d.d..d.d.d..",
                    ".d.d.d....d.d.d.",
                ],
                [
                    ".o.oecccccceo.o.",
                    ".oooecccccceooo.",
                    "..o..wkcckw..o..",
                    "..o..cckkcc..o..",
                    "...opcpccpcpo...",
                    "...cpcpccpcpc...",
                    "..cpcpcppcpcpc..",
                    "..cccccccccccc..",
                    "..d.d.d..d.d.d..",
                    ".d.d.d....d.d.d.",
                ],
                [
                    ".....cccccc.....",
                    "....ecccccce....",
                    ".o.oeckcckceo.o.",
                    ".ooo.cckkcc.ooo.",
                    "..o.pcpccpcp.o..",
                    "...cpcpccpcpc...",
                    "..cpcpcppcpcpc..",
                    "..cccccccccccc..",
                    "..d.d.d..d.d.d..",
                    ".d.d.d....d.d.d.",
                ],
            ],
            sequence: [0, 1, 0, 1, 0, 1, 0, 2]
        ),
        CrabSprite(
            number: 3, name: "Jarvis",
            palette: ["o": 0x4FB3D9, "d": 0x2A6F8F, "a": 0xAAF0FF, "r": 0xF05050, "g": 0x5AE678, "k": 0x18181C],
            frames: [
                [
                    ".......rr.......",
                    ".......dd.......",
                    "................",
                    ".o.o.oooooo.o.o.",
                    ".ooo.oaaaao.ooo.",
                    "..o.oooooooo.o..",
                    "...oooooooooo...",
                    "....oooooooo....",
                    "....d..dd..d....",
                    "...dd..dd..dd...",
                ],
                [
                    ".......gg.......",
                    ".......dd.......",
                    ".o.o........o.o.",
                    ".ooo.oooooo.ooo.",
                    "..o..oaaaao..o..",
                    "...oooooooooo...",
                    "....oooooooo....",
                    "....oooooooo....",
                    "....d..dd..d....",
                    "...dd..dd..dd...",
                ],
            ],
            sequence: [0, 1, 0, 1, 0, 1, 0, 0]
        ),
        CrabSprite(
            number: 4, name: "TARS",
            palette: ["o": 0xA5AAB2, "l": 0x787D87, "g": 0x78DCFF, "d": 0x50555F],
            frames: [
                [
                    "....oo....ll....",
                    "....oollooll....",
                    "o.o.oollooll.o.o",
                    "ooo.ooggggll.ooo",
                    ".o..oollooll..o.",
                    "...ooolloollo...",
                    "....oollooll....",
                    "....oollooll....",
                    "....oollooll....",
                    "......lloo......",
                ],
                [
                    "......lloo......",
                    "o.o.oollooll.o.o",
                    "ooo.ooggggll.ooo",
                    ".o..oollooll..o.",
                    "...ooolloollo...",
                    "....oollooll....",
                    "....oollooll....",
                    "....oollooll....",
                    "....oollooll....",
                    "....oo....ll....",
                ],
            ],
            sequence: [0, 1, 0, 1, 0, 1, 0, 0]
        ),
        CrabSprite(
            number: 5, name: "Watson",
            palette: ["o": 0xAA734B, "d": 0x6E462D, "k": 0x18181C, "w": 0xF0F0F0],
            frames: [
                [
                    "................",
                    "......kkkk......",
                    ".o.o.kkkkkk.o.o.",
                    ".ooo.kkkkkk.ooo.",
                    "..o.kkkkkkkk.o..",
                    "...oowoooowoo...",
                    "..ooookkkkoooo..",
                    "..oooddddddooo..",
                    "..d.d.d..d.d.d..",
                    ".d.d.d....d.d.d.",
                ],
                [
                    "................",
                    "......kkkk......",
                    ".o.o.kkkkkk.o.o.",
                    ".ooo.kkkkkk.ooo.",
                    "..o.kkkkkkkk.o..",
                    "...oodoooodoo...",
                    "..ooo.kkkk.ooo..",
                    "..oooddddddooo..",
                    "..d.d.d..d.d.d..",
                    ".d.d.d....d.d.d.",
                ],
                [
                    "................",
                    "......kkkk......",
                    ".o.o.kkkkkk.o.o.",
                    ".ooo.kkkkkk.ooo.",
                    "..o.kkkkkkkk.o..",
                    "...oooooooooo...",
                    "..ooookkkkoooo..",
                    "..oooddddddooo..",
                    "..d.d.d..d.d.d..",
                    ".d.d.d....d.d.d.",
                ],
            ],
            sequence: [0, 1, 0, 1, 0, 1, 0, 2]
        ),
        CrabSprite(
            number: 6, name: "Sancho",
            palette: ["o": 0xE8B84A, "d": 0xAA7D28, "k": 0x18181C, "w": 0xF0F0F0],
            frames: [
                [
                    "................",
                    "................",
                    "................",
                    "o.o.oooooooo.o.o",
                    "oooooooooooooooo",
                    ".oowkooooookwoo.",
                    ".oooooooooooooo.",
                    ".oooooooooooooo.",
                    "..oooooooooooo..",
                    "...d.d.dd.d.d...",
                ],
                [
                    "................",
                    "................",
                    "................",
                    "....oooooooo....",
                    "o.oooooooooooo.o",
                    "ooodkooooookdooo",
                    ".oooooooooooooo.",
                    ".oooooooooooooo.",
                    "..oooooooooooo..",
                    "...d.d.dd.d.d...",
                ],
                [
                    "................",
                    "................",
                    "................",
                    "o.o.oooooooo.o.o",
                    "oooooooooooooooo",
                    ".oookooooookooo.",
                    ".oooooooooooooo.",
                    ".oooooooooooooo.",
                    "..oooooooooooo..",
                    "...d.d.dd.d.d...",
                ],
            ],
            sequence: [0, 1, 0, 1, 0, 1, 0, 2]
        ),
        CrabSprite(
            number: 7, name: "Igor",
            palette: ["o": 0x8C9B69, "d": 0x5A6441, "k": 0x18181C, "w": 0xF0F0F0],
            frames: [
                [
                    "................",
                    "................",
                    "....ooo.........",
                    "..oooooo..wkw...",
                    ".ooooooooo.w..w.",
                    "..oooooooooo.o..",
                    ".o.ooooooooooo.o",
                    ".oooooooooooooo.",
                    "..d.d.d..d.d.d..",
                    ".d.d.d....d.d.d.",
                ],
                [
                    "................",
                    "....ooo.........",
                    "..oooooo........",
                    ".ooooooooowkw...",
                    "..ooooooooow..w.",
                    "..oooooooooo.o.o",
                    "...ooooooooooooo",
                    ".ooooooooooooo..",
                    "o.d.d.d..d.d.d..",
                    ".d.d.d....d.d.d.",
                ],
                [
                    "................",
                    "................",
                    "....ooo.........",
                    "..oooooo...k....",
                    ".ooooooooo.o....",
                    "..oooooooooo.o..",
                    ".o.ooooooooooo.o",
                    ".oooooooooooooo.",
                    "..d.d.d..d.d.d..",
                    ".d.d.d....d.d.d.",
                ],
            ],
            sequence: [0, 1, 0, 1, 0, 1, 0, 2]
        ),
        CrabSprite(
            number: 8, name: "Samwise",
            palette: ["o": 0xDC6E50, "s": 0xCDAA7D, "d": 0x8C6946, "k": 0x18181C, "w": 0xF0F0F0],
            frames: [
                [
                    "......ssssss....",
                    ".....ssddddss...",
                    "....ssdssssdss..",
                    "....sdsddddsds..",
                    ".k..sdsdssdsds..",
                    ".o..sdsdddsdss..",
                    "oo.ossdsssssss..",
                    "ooooossddddss...",
                    ".d.d.dssssss....",
                    "d.d.d...........",
                ],
                [
                    "......ssssss....",
                    ".....ssddddss...",
                    "....ssdssssdss..",
                    ".k..sdsddddsds..",
                    ".o..sdsdssdsds..",
                    "o.o.sdsdddsdss..",
                    "ooooossdsssssss.",
                    ".oooossddddss...",
                    ".d.d.dssssss....",
                    "d.d.d...........",
                ],
            ],
            sequence: [0, 1, 0, 1, 0, 1, 0, 0]
        ),
        CrabSprite(
            number: 9, name: "Passepartout",
            palette: ["o": 0xD9534F, "d": 0x963232, "k": 0x18181C, "w": 0xF0F0F0],
            frames: [
                [
                    "................",
                    "................",
                    "o.o..........o.o",
                    "ooo..w....w..ooo",
                    ".o...o....o...o.",
                    "..oooooooooooo..",
                    ".oooooooooooooo.",
                    "d.dooooooooood.d",
                    "d..d.d....d.d..d",
                    "d...d..dd..d...d",
                ],
                [
                    "................",
                    "o.o..........o.o",
                    "ooo..........ooo",
                    ".o...w....w...o.",
                    "..o..o....o..o..",
                    "..oooooooooooo..",
                    ".oooooooooooooo.",
                    "d.dooooooooood.d",
                    "d..d.d....d.d..d",
                    "d...d..dd..d...d",
                ],
                [
                    "................",
                    "................",
                    "o.o..........o.o",
                    "ooo..o....o..ooo",
                    ".o...o....o...o.",
                    "..oooooooooooo..",
                    ".oooooooooooooo.",
                    "d.dooooooooood.d",
                    "d..d.d....d.d..d",
                    "d...d..dd..d...d",
                ],
            ],
            sequence: [0, 1, 0, 1, 0, 1, 0, 2]
        ),
        CrabSprite(
            number: 10, name: "Smithers",
            palette: ["o": 0xE68FAC, "d": 0xAA5A78, "k": 0x18181C, "w": 0xF0F0F0],
            frames: [
                [
                    "................",
                    ".....kkkkkk.....",
                    ".o.o.kwkkwk.o.o.",
                    ".ooo.kkkkkk.ooo.",
                    "..o...o..o...o..",
                    "...oooooooooo...",
                    "...oooooooooo...",
                    "...oooooooooo...",
                    "...d.d.dd.d.d...",
                    "..d.d..dd..d.d..",
                ],
                [
                    ".o.o........o.o.",
                    ".ooo.kkkkkk.ooo.",
                    "..o..kwkkwk..o..",
                    "..o..kkkkkk..o..",
                    "...o..o..o..o...",
                    "...oooooooooo...",
                    "...oooooooooo...",
                    "...oooooooooo...",
                    "...d.d.dd.d.d...",
                    "..d.d..dd..d.d..",
                ],
                [
                    "................",
                    ".....kkkkkk.....",
                    ".o.o.kkkkkk.o.o.",
                    ".ooo.kkkkkk.ooo.",
                    "..o...o..o...o..",
                    "...oooooooooo...",
                    "...oooooooooo...",
                    "...oooooooooo...",
                    "...d.d.dd.d.d...",
                    "..d.d..dd..d.d..",
                ],
            ],
            sequence: [0, 1, 0, 1, 0, 1, 0, 2]
        ),
        CrabSprite(
            number: 11, name: "Dobby",
            palette: ["s": 0xBEC3A5, "e": 0xA0A887, "g": 0x6EC85A, "k": 0x18181C, "c": 0xE1D7BE, "o": 0xBEC3A5, "d": 0x969B7D],
            frames: [
                [
                    "......ssss......",
                    "ee...ssssss...ee",
                    ".eeeesgssgseeee.",
                    "....ssksskss....",
                    ".....ssssss.....",
                    "...occcccccco...",
                    "o.o.cccccccc.o.o",
                    "ooo.cccccccc.ooo",
                    ".....d....d.....",
                    "....dd....dd....",
                ],
                [
                    "......ssss......",
                    ".....ssssss.....",
                    ".eeeesgssgseeee.",
                    "ee..ssksskss..ee",
                    ".o.o.ssssss.o.o.",
                    ".oooccccccccooo.",
                    "....cccccccc....",
                    "....cccccccc....",
                    ".....d....d.....",
                    "....dd....dd....",
                ],
            ],
            sequence: [0, 1, 0, 1, 0, 1, 0, 0]
        ),
        CrabSprite(
            number: 12, name: "Baymax",
            palette: ["o": 0xECECF0, "k": 0x282830, "d": 0xA0A0AC],
            frames: [
                [
                    "................",
                    "......oooo......",
                    "....oooooooo....",
                    "...oooooooooo...",
                    "...okkooookko...",
                    "...okkkkkkkko...",
                    "o.oooooooooooo.o",
                    "oooooooooooooooo",
                    "...oooooooooo...",
                    "....d..dd..d....",
                ],
                [
                    "......oooo......",
                    "....oooooooo....",
                    "...oooooooooo...",
                    "..oooooooooooo..",
                    "..ookkooookkoo..",
                    "o.ookkkkkkkkoo.o",
                    "oooooooooooooooo",
                    "..oooooooooooo..",
                    "...oooooooooo...",
                    "....d..dd..d....",
                ],
            ],
            sequence: [0, 1, 0, 1, 0, 1, 0, 0]
        ),
    ]
}
