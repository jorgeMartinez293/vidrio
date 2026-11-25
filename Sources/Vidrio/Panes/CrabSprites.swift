import CoreGraphics

/// A pixel-art crab for a subagent pane's header: 16x10 px frames, `.` transparent.
struct CrabSprite {
    let number: Int
    let name: String
    /// sRGB, 0xRRGGBB.
    let palette: [Character: UInt32]
    /// Rows of palette characters. Frame 0 is the resting frame.
    let frames: [[String]]
    /// Frame indices played in a loop, one step per animation tick.
    let sequence: [Int]
}

extension CrabSprite {
    nonisolated(unsafe) private static var cache: [Int: CGImage] = [:]

    /// Rendered once per crab and frame. Main thread only (the cache is unguarded).
    func image(frame: Int) -> CGImage {
        let key = number * 100 + frame
        if let cached = Self.cache[key] { return cached }
        let rows = frames[frame]
        let width = 16, height = 10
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
        let image = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!.makeImage()!
        Self.cache[key] = image
        return image
    }
}

/// The twelve crabs, by number. Frames A and B come from the design's appendix; a third
/// frame, where the crab has white eyes, is a blink.
enum CrabSprites {
    /// Wraps, so any number maps to a crab: 13 is 1, 0 is 12.
    static func crab(_ number: Int) -> CrabSprite {
        all[((number - 1) % all.count + all.count) % all.count]
    }

    static let all: [CrabSprite] = [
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
