// The YarBar ginger cat. Every letter is one pixel, so edit the art right here.
// B fur  D stripe  C cream  I inner ear  N nose  G eye  P dark  S symbol  . empty

struct CatFrame {
    var rows: [String]
    var lift: Int = 0   // pixels to hop up (0 or 1)
}

enum Cat {
    static let width = 22
    static let height = 15

    private static let ears = [
        ".B............B.",
        ".BB..........BB.",
        ".BIBBBDBBDBBBIB.",
        ".BBBBBDBBDBBBBB.",
    ]
    private static let eyesOpen = [".BGPGBBBBBBGPGB.", ".BGPGBBBBBBGPGB."]
    private static let eyesLeft = [".BPGGBBBBBBPGGB.", ".BPGGBBBBBBPGGB."]
    private static let eyesRight = [".BGGPBBBBBBGGPB.", ".BGGPBBBBBBGGPB."]
    private static let eyesClosed = [".BBBBBBBBBBBBBB.", ".BPPPBBBBBBPPPB."]
    private static let eyesHappy = [".BBPBBBBBBBBPBB.", ".BPBPBBBBBBPBPB."]
    private static let eyesWorried = [".BPBBBBBBBBBBPB.", ".BBPPBBBBBBPPBB."]
    private static let muzzle = [
        ".DDBBBCNNCBBBDD.",
        ".BBBBCCPPCCBBBB.",
        "..DBBBCCCCBBBD..",
    ]
    private static let sit = [
        "...BBCCCCCCBB...",
        "..DBBCCCCCCBBD..",
        "..BBBCCCCCCBBB..",
        "..DBBBCCCCBBBD..",
        "..CCC.BBBB.CCC..",
    ]
    private static let typeLeft = [
        "...BBCCCCCCBB...",
        "..DBBCCCCCCBBD..",
        "..CCCCCCCCCBBB..",
        "..DBBBCCCCBBBD..",
        "......BBBB.CCC..",
    ]
    private static let typeRight = [
        "...BBCCCCCCBB...",
        "..DBBCCCCCCBBD..",
        "..BBBCCCCCCCCC..",
        "..DBBBCCCCBBBD..",
        "..CCC.BBBB......",
    ]
    private static let wave = [
        "CC.BBCCCCCCBB...",
        "BBBBBCCCCCCBBD..",
        "...BBCCCCCCBBB..",
        "..DBBBCCCCBBBD..",
        "..CCC.BBBB.CCC..",
    ]
    // The tail covers the 8 rightmost columns of rows 7...13.
    private static let tailUp = [
        ".....BB.", "......BB", "......DD", "......BB", ".....BB.", "BDBBDB..", "........",
    ]
    private static let tailSide = [
        "........", "........", "....BBB.", "...DD...", "..BB....", "BDB.....", "........",
    ]
    // Symbols sit in the 6 rightmost columns of rows 0...5.
    private static let none = Array(repeating: "......", count: 6)
    private static let zzz = ["..SSSS", "....S.", "...S..", "..SSSS", "......", "......"]
    private static let bang = ["..SS..", "..SS..", "..SS..", "......", "..SS..", "......"]
    private static let sparkA = ["...S..", "..SSS.", "...S..", "......", "......", "......"]
    private static let sparkB = ["......", "......", "....S.", "...SSS", "....S.", "......"]

    static func frame(_ phase: Phase, tick: Int) -> CatFrame {
        func make(_ eyes: [String], _ body: [String], tail: [String], _ symbol: [String], lift: Int = 0) -> CatFrame {
            var grid = (ears + eyes + muzzle + body).map { Array($0 + "......") }
            for (y, row) in symbol.enumerated() {
                for (x, c) in row.enumerated() where c != "." { grid[y][16 + x] = c }
            }
            for (y, row) in tail.enumerated() {
                for (x, c) in row.enumerated() where c != "." { grid[7 + y][14 + x] = c }
            }
            return CatFrame(rows: grid.map { String($0) }, lift: lift)
        }
        let odd = tick % 2 == 1
        let slow = (tick / 2) % 2 == 0
        switch phase {
        case .ready:
            return make(eyesClosed, sit, tail: tailSide, (tick / 4) % 2 == 0 ? zzz : none)
        case .working:
            let eyes = [eyesLeft, eyesLeft, eyesOpen, eyesRight, eyesRight, eyesOpen][tick % 6]
            return make(eyes, odd ? typeLeft : typeRight, tail: slow ? tailUp : tailSide, none)
        case .needsYou:
            return make(eyesOpen, odd ? wave : sit, tail: tailUp, bang, lift: odd ? 1 : 0)
        case .done:
            return make(eyesHappy, sit, tail: slow ? tailUp : tailSide, slow ? sparkA : sparkB)
        case .failed:
            return make(eyesWorried, sit, tail: tailSide, bang)
        }
    }

    /// RGB for each letter.
    static func color(_ c: Character, _ phase: Phase) -> (Double, Double, Double)? {
        switch c {
        case "B": return (0.96, 0.58, 0.20)
        case "D": return (0.78, 0.38, 0.08)
        case "C": return (1.0, 0.92, 0.80)
        case "I", "N": return (0.98, 0.60, 0.62)
        case "G": return (0.56, 0.90, 0.42)
        case "P": return (0.16, 0.09, 0.05)
        case "S":
            switch phase {
            case .ready: return (0.62, 0.66, 0.74)
            case .failed: return (1.0, 0.35, 0.35)
            default: return (1.0, 0.88, 0.30)
            }
        default: return nil
        }
    }
}
