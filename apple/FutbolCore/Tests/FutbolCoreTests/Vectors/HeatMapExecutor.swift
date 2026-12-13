import Foundation
@testable import FutbolCore

/// Executor for `heatMap` table vectors (task 9.24; schema `case-heatMap`). Port of
/// android/core/src/test/kotlin/futbol/core/vectors/HeatMapExecutor.kt (without `caseOf`, which
/// only serves the Kotlin recording test; the cases are never re-recorded from Swift). Per case:
/// the `record` fixture under `shared/` must exist (else the vector is malformed) and decode with
/// `MatchRecordCodec`; `HeatMap.compute` with the `selection` must give exactly `noRoute`, or
/// `theta`, `frame`, `max` and `counts`.
enum HeatMapExecutor {
    private static let caseKeys: Set<String> = ["note", "record", "selection", "expect"]
    private static let expectKeys: Set<String> = ["noRoute", "theta", "frame", "max", "counts"]
    private static let frameKeys = ["uMin", "vMin", "width", "height"]

    private struct Want {
        var noRoute: Bool
        var theta: [Int64]?
        var frame: [Int64]?
        var max: Int?
        var counts: [[Int]]?
    }

    static func prepare(_ v: VectorLoader.Loaded) throws -> () -> [String] {
        let shared = try SharedPaths.sharedDir()
        let runs = try v.top["cases"].arr(nonEmpty: true).map { try parseCase($0, shared) }
        return {
            var out: [String] = []
            for (i, r) in runs.enumerated() {
                let chk = Check("\(v.id) case \(i)")
                r(chk)
                out += chk.out
            }
            return out
        }
    }

    private static func parseCase(_ c: VectorNode, _ shared: URL) throws -> CaseRun {
        let o = try c.obj(caseKeys, caseKeys.subtracting(["note"]))
        let recNode = try o["record"]
        let path = try recNode.str()
        if path.range(of: "^fixtures/(match-record|fit)/[A-Za-z0-9][A-Za-z0-9._-]*\\.json$", options: .regularExpression) == nil {
            throw recNode.fail("not a fixture path: \(path)")
        }
        let file = shared.appendingPathComponent(path)
        var isDir: ObjCBool = false
        if !FileManager.default.fileExists(atPath: file.path, isDirectory: &isDir) || isDir.boolValue {
            throw recNode.fail("record file not found under shared/: \(path)")
        }
        let sel = try o["selection"]
        let selection: HeatMap.Selection
        if sel.isString {
            _ = try sel.enumName(["whole"])
            selection = .whole
        } else {
            let p = try sel.int()
            if !(1...4).contains(p) { throw sel.fail("selection is \"whole\" or a Period 1..4, got \(p)") }
            selection = .period(p)
        }
        let eNode = try o["expect"]
        let e = try eNode.obj(expectKeys)
        var noRoute = false
        if let nr = e.opt("noRoute") {
            if !(try nr.bool()) { throw nr.fail("noRoute is true when given") }
            noRoute = true
        }
        if noRoute && (e.has("max") || e.has("counts")) { throw eNode.fail("noRoute with max or counts") }
        if !noRoute && expectKeys.subtracting(["noRoute"]).contains(where: { !e.has($0) }) {
            throw eNode.fail("a grid needs theta, frame, max and counts")
        }
        let theta = try e.opt("theta").map { n -> [Int64] in
            let t = try n.obj(["cos", "sin"], ["cos", "sin"])
            return [try t["cos"].long(), try t["sin"].long()]
        }
        let frame = try e.opt("frame").map { n -> [Int64] in
            let f = try n.obj(Set(frameKeys), Set(frameKeys))
            return try frameKeys.map { try f[$0].long() }
        }
        let max = try e.opt("max")?.int()
        let counts = try e.opt("counts").map { n -> [[Int]] in
            let rows = try n.arr()
            if rows.count != HeatMap.rows { throw n.fail("counts has \(HeatMap.rows) rows") }
            return try rows.map { row in
                let cells = try row.arr()
                if cells.count != HeatMap.cols { throw row.fail("a row has \(HeatMap.cols) columns") }
                return try cells.map { try $0.int() }
            }
        }
        let want = Want(noRoute: noRoute, theta: theta, frame: frame, max: max, counts: counts)
        return { chk in
            let data: Data
            do {
                data = try Data(contentsOf: file)
            } catch {
                return chk.add("\(chk.place) record: cannot read \(path): \(error)")
            }
            switch MatchRecordCodec.decode(data) {
            case .rejected(let rule): chk.eq("record", "valid", "rejected (\(rule))")
            case .ok(let record): compare(chk, want, HeatMap.compute(record, selection))
            }
        }
    }

    private static func compare(_ chk: Check, _ w: Want, _ got: HeatMapModel) {
        if w.noRoute { return chk.eq("noRoute", true, got == .noRoute) }
        guard case .grid(let g) = got else { return chk.eq("grid", "a grid", "noRoute") }
        chk.eq("theta", w.theta, [g.cos, g.sin])
        chk.eq("frame", w.frame, [g.uMin, g.vMin, g.width, g.height])
        chk.eq("max", w.max, g.max)
        let wc = w.counts!
        for r in 0..<HeatMap.rows where wc[r] != g.counts[r] { chk.eq("counts[\(r)]", wc[r], g.counts[r]) }
    }
}
