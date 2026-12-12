import Foundation
@testable import FutbolCore

/// Loads every Behaviour_Vector under `shared/vectors` (design "Behaviour_Vector format").
/// Files are read in ascending byte order of their names; a file holds one vector object or a
/// non-empty array. Ids are unique across all files, including vectors not targeting `apple`.
enum VectorLoader {
    static let target = "apple"
    static let topCommon: Set<String> = ["id", "title", "targets", "kind"]
    static let targets: Set<String> = ["garmin", "android", "apple"]
    static let tableKinds: Set<String> = [
        "tap", "swipe", "back", "consumesUnmapped", "periods", "format", "scoreLine", "units",
        "hrZones", "settingsLoad", "settingsSet", "shootout",
    ]
    static let laterKinds: Set<String> = ["settingsPush", "liveStatus", "heatMap"]

    struct Loaded {
        var file: String
        var index: Int
        var single: Bool
        var id: String
        var kind: String
        var targets: Set<String>
        var top: VectorNode.Obj
    }

    struct Malformed {
        var file: String
        var index: Int
        var single: Bool
        var error: VectorFormatError

        /// `<file>#<index> malformed: <pointer> <msg>`, or `<file> malformed: ...` for a single-object file.
        var label: String {
            (single ? file : "\(file)#\(index)") + " malformed: \(error.pointer) \(error.msg)"
        }
    }

    enum Entry {
        case loaded(Loaded)
        case malformed(Malformed)
    }

    /// The `*.json` vector files of `dir` (not `vector.schema.json`), sorted by name bytes.
    static func files(_ dir: URL) throws -> [URL] {
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        return names.filter { $0.hasSuffix(".json") && $0 != "vector.schema.json" }
            .sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
            .map { dir.appendingPathComponent($0) }
    }

    static func load(_ vectorsDir: URL) throws -> [Entry] {
        var out: [Entry] = []
        var seen: [String: String] = [:]
        for f in try files(vectorsDir) {
            let name = f.lastPathComponent
            out += loadFile(name, try Data(contentsOf: f), &seen)
        }
        return out
    }

    /// Parses one file's text (also used by the loader tests on inline JSON).
    static func loadFile(_ name: String, _ data: Data, _ seen: inout [String: String]) -> [Entry] {
        let root: VectorNode
        do {
            root = VectorNode(file: name, pointer: "", value: try JSONValue.parse(data))
        } catch {
            return [.malformed(Malformed(file: name, index: 0, single: true, error: VectorFormatError(file: name, pointer: "/", msg: "not valid JSON: \(error)")))]
        }
        let single = !root.isArray
        let items: [VectorNode]
        if root.isArray {
            do {
                items = try root.arr(nonEmpty: true)
            } catch let e as VectorFormatError {
                return [.malformed(Malformed(file: name, index: 0, single: false, error: e))]
            } catch {
                return []
            }
        } else if root.isObject {
            items = [root]
        } else {
            return [.malformed(Malformed(file: name, index: 0, single: true, error: root.fail("a vector file holds an object or a non-empty array")))]
        }
        var out: [Entry] = []
        for (i, n) in items.enumerated() {
            do {
                out.append(.loaded(try parseTop(n, i, single, &seen)))
            } catch let e as VectorFormatError {
                out.append(.malformed(Malformed(file: name, index: i, single: single, error: e)))
            } catch {
                out.append(.malformed(Malformed(file: name, index: i, single: single, error: n.fail("\(error)"))))
            }
        }
        return out
    }

    private static func parseTop(_ n: VectorNode, _ index: Int, _ single: Bool, _ seen: inout [String: String]) throws -> Loaded {
        let head = try n.anyObj()
        let kind = try head["kind"].str()
        let body: Set<String>
        if kind == "match" {
            body = ["store", "steps", "final", "journal"]
        } else if tableKinds.contains(kind) || laterKinds.contains(kind) || kind == "present" {
            body = ["cases"]
        } else {
            throw try head["kind"].fail("unknown kind \"\(kind)\"")
        }
        let top = try n.obj(topCommon.union(body), topCommon.union(kind == "match" ? ["steps"] : ["cases"]))
        let idNode = try top["id"]
        let id = try idNode.str()
        let ok = id.count <= 80 && !id.isEmpty && id.split(separator: "-", omittingEmptySubsequences: false).allSatisfy { part in
            !part.isEmpty && part.allSatisfy { ($0 >= "a" && $0 <= "z") || ($0 >= "0" && $0 <= "9") }
        }
        if !ok { throw idNode.fail("id \"\(id)\" is not lower-case kebab-case of at most 80 characters") }
        if let prev = seen[id] { throw idNode.fail("duplicate id \"\(id)\" (first in \(prev))") }
        seen[id] = n.file + n.pointer
        _ = try top["title"].str()
        let t = try top["targets"].arr(nonEmpty: true).map { try $0.enumName(targets) }
        if Set(t).count != t.count { throw try top["targets"].fail("duplicate target") }
        return Loaded(file: n.file, index: index, single: single, id: id, kind: kind, targets: Set(t), top: top)
    }
}
