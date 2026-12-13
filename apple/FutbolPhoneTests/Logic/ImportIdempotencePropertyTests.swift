// Feature: multi-platform-watch-apps, Property 17: Import idempotence (task 9.32)
//
// For any sequence of imports of activities drawn from a small set of fitActivityIds, the store
// holds exactly one Match per fitActivityId, with the content of the last import and the id of
// the first. Port of android/phone/src/test/kotlin/futbol/phone/importfit/
// ImportIdempotencePropertyTest.kt (task 6.33): same seeds (117000 + i), 120 iterations, the same
// LCG and the same draw order, so a seed builds the same sequence of steps on both companions.
// Each sequence mixes imports (random valid Garmin_App FitActivity values whose file_id is one of
// 2 to 4 fixed ids, so the same fitActivityId comes back with new content), synced records,
// deletions of an import (the next import of that id then gets a new id), re-imports whose atomic
// write fails (the old Match stays), and store reopenings over the same files (no cached state).
//
// Differences from Kotlin: the import step is the real `FitImporter` path (fake decoder, real
// `MatchStore`, Core `FitImportMapper` and codec), so new ids are the importer's random UUIDs and
// are checked for freshness instead of being predicted. iOS has no Health state, so synced
// records have no `.health` file and nothing about Health is asserted. Even seeds run over
// `MemoryStoreIo`, odd seeds over `FileStoreIo` in a temporary directory (real atomic rename).
// **Validates: Requirement 21.5**
import Foundation
import FutbolCore
import XCTest
@testable import FutbolPhone

/// The Core test Prng (`FutbolCoreTests/Support/Prng.swift`, not importable from this target) plus
/// Kotlin's `choose`: the same LCG, so seeds mean the same thing on every platform.
private final class ImportPrng {
    private var s: Int64
    init(_ seed: Int) {
        s = Int64(truncatingIfNeeded: seed) & 0x7FFF_FFFF
    }
    func next() -> Int {
        s = (s &* 1_103_515_245 &+ 12345) % 2_147_483_648
        return Int(s)
    }
    func intIn(_ lo: Int, _ hi: Int) -> Int { lo + next() % (hi - lo + 1) }
    /// In 0...n - 1 from the high bits: the LCG's low bits cycle, so branch choices use these.
    func choose(_ n: Int) -> Int { (next() >> 16) % n }
}

/// `StoreIo` wrapper that makes every write throw while `failWrites` is set (a full disk).
private final class FailableIo: StoreIo {
    let inner: StoreIo
    var failWrites = false
    init(_ inner: StoreIo) {
        self.inner = inner
    }
    func read(_ name: String) throws -> Data? { try inner.read(name) }
    func writeAtomic(_ name: String, _ bytes: Data) throws {
        if failWrites { throw StoreIoError(what: "write failed") }
        try inner.writeAtomic(name, bytes)
    }
    func list() -> [String] { inner.list() }
    @discardableResult func delete(_ name: String) -> Bool { inner.delete(name) }
}

@MainActor
final class ImportIdempotencePropertyTests: XCTestCase {
    private static let seedBase = 117_000
    private static let iterations = 120
    private static let dev = 0
    private static let t0: Int64 = 1_100_000_000
    private static let syncedFixtures = ["valid-regulation", "valid-score-off", "valid-lost", "valid-knockout-et-shootout"]

    private static let fields: [FitActivity.FieldDescription] = [
        (0, "period"), (1, "stoppage_time"), (2, "half_length"), (3, "num_periods"), (4, "position"), (10, "playing_time"),
    ].map { FitActivity.FieldDescription(devIndex: dev, fieldNumber: $0.0, name: $0.1) }

    private func devs(_ p: [(Int, Int64)]) -> [FitActivity.DevKey: Int64] {
        var m: [FitActivity.DevKey: Int64] = [:]
        for (n, v) in p { m[FitActivity.DevKey(devIndex: Self.dev, fieldNumber: n)] = v }
        return m
    }

    /// A random valid Garmin_App activity with `fileId` (so its fitActivityId is fixed). Draw
    /// order as Kotlin `activity`.
    private func activity(_ rng: ImportPrng, _ fileId: FitActivity.FileId) -> FitActivity {
        let start = Self.t0 + Int64(rng.intIn(0, 1_000_000))
        let halfLen = rng.intIn(1, 60)
        var laps: [FitLap] = []
        var t = start
        let numLaps = 2 + rng.choose(2)
        for p in 1...numLaps {
            if p > 1 { t += Int64(rng.intIn(0, 120)) }
            let playing = rng.intIn(20, 120)
            let sideline = rng.intIn(0, 20)
            let stoppage = rng.intIn(0, 20)
            laps.append(FitLap(startTime: t, totalTimerTimeS: Double(playing + sideline),
                               dev: devs([(0, Int64(p)), (1, Int64(stoppage)), (10, Int64(playing)), (11, Int64(sideline))])))
            t += Int64(playing + sideline)
        }
        var sDev = devs([(2, Int64(halfLen)), (3, 2), (4, Int64(rng.intIn(0, 4)))])
        if rng.choose(2) == 0 {
            let home = rng.intIn(0, 9)
            let away = rng.intIn(0, 9)
            sDev.merge(devs([(5, Int64(home)), (6, Int64(away))])) { _, n in n }
        }
        var dist = 0.0
        var records: [FitRecord] = []
        for s in stride(from: start, through: t, by: 2) {
            dist += Double(rng.intIn(0, 80)) / 10.0
            let lat = Int32(614_000_000 + rng.intIn(0, 3000))
            let lon = Int32(-1_200_000 + rng.intIn(0, 3000))
            let hr = rng.intIn(80, 190)
            let speed = Double(rng.intIn(0, 70)) / 10.0
            let acc = Double(rng.intIn(1, 30))
            records.append(FitRecord(timestamp: s, latSemicircles: lat, lonSemicircles: lon, distanceM: dist,
                                     heartRate: hr, enhancedSpeedMps: speed, gpsAccuracyM: acc))
        }
        let elapsed = Double(t - start + Int64(rng.intIn(0, 30)))
        let calories = Double(rng.intIn(100, 900))
        let session = FitSession(startTime: start, totalElapsedTimeS: elapsed, totalDistanceM: dist, avgHr: 140, maxHr: 190,
                                 enhancedMaxSpeedMps: 7.0, totalCalories: calories, dev: sDev)
        let version = Int64(rng.intIn(1, 30))
        return FitActivity(
            fileId: fileId, sessions: [session], laps: laps, records: records,
            developerDataIds: [FitActivity.DevDataId(index: Self.dev, applicationId: FitImportMapper.garminAppId, applicationVersion: version)],
            fieldDescriptions: Self.fields
        )
    }

    private func fitIdOf(_ f: FitActivity.FileId) -> String {
        "\(f.manufacturer!)-\(f.product!)-\(f.serialNumber!)-\(f.timeCreated!)"
    }

    private var idCounter = 0
    private func newSyncedId() -> String {
        idCounter += 1
        return String(format: "00000000-0000-4000-8000-%012ld", idCounter)
    }

    /// The real import path: `FitImporter` with a decoder that returns `a`.
    private func importOnce(_ store: MatchStore, _ log: PhoneLog, _ a: FitActivity) async -> ImportResult {
        let importer = FitImporter(store: store, log: log, decoder: FakeFitDecoder(.ok(a)))
        return await importer.import(BytesFitSource(Data(repeating: 7, count: 64)))
    }

    func testReimportReplacesKeepsFirstIdAndTouchesNothingElse() async throws {
        var reimports = 0
        var failedWrites = 0
        var reopens = 0
        var deletes = 0
        let syncedSource: [MatchRecord] = try Self.syncedFixtures.map {
            guard case .ok(let r) = MatchRecordCodec.decode(Fixture.bytes($0)) else { throw StoreIoError(what: "fixture \($0)") }
            return r
        }
        for i in 0..<Self.iterations {
            let seed = Self.seedBase + i
            let rng = ImportPrng(seed)
            let dir: TempDir? = i % 2 == 1 ? TempDir() : nil
            defer { dir?.remove() }
            let io = FailableIo(dir.map { FileStoreIo(dir: $0.url) } ?? MemoryStoreIo())
            let lines = LogLines()
            let log = lines.logger()
            var store = MatchStore(io: io, log: log)
            let fileIds = (0..<(2 + rng.choose(3))).map { k in
                FitActivity.FileId(type: FitImportMapper.fileTypeActivity, manufacturer: 1, product: 4024 + Int64(k % 2),
                                   serialNumber: 3_000_000_000 + Int64(rng.intIn(0, 9)) * 10 + Int64(k), timeCreated: Self.t0 + Int64(k))
            }
            // Model: fitActivityId -> (id of the first import since the last delete, last import's bytes).
            var imports: [String: (id: String, bytes: Data)] = [:]
            var synced: [String: Data] = [:]
            let steps = rng.intIn(6, 16)
            for step in 0..<steps {
                let at = "seed=\(seed) step=\(step)"
                switch rng.choose(10) {
                case 0...5: // import, often of an id already stored
                    let fid = fileIds[rng.choose(fileIds.count)]
                    let key = fitIdOf(fid)
                    let before = imports[key]
                    let fails = before != nil && rng.choose(6) == 0
                    let a = activity(rng, fid)
                    if fails {
                        io.failWrites = true
                        let r = await importOnce(store, log, a)
                        io.failWrites = false
                        XCTAssertEqual(r, .failed("StoreIoError"), "\(at) write should fail")
                        failedWrites += 1
                    } else {
                        let r = await importOnce(store, log, a)
                        guard case .imported(let id, let replaced) = r else { return XCTFail("\(at) import gave \(r)") }
                        XCTAssertEqual(replaced, before != nil, "\(at) replaced")
                        if let before {
                            XCTAssertEqual(id, before.id, "\(at) re-import keeps the first id")
                            reimports += 1
                        } else {
                            XCTAssertTrue(MatchStore.isValidId(id), "\(at) id \(id)")
                            XCTAssertTrue(synced[id] == nil && !imports.values.contains { $0.id == id }, "\(at) new import id is new")
                        }
                        let bytes = try XCTUnwrap(store.getBytes(id), at)
                        guard case .mapped(let want) = FitImportMapper.map(a, id) else { return XCTFail("\(at) map") }
                        XCTAssertEqual(bytes, MatchRecordCodec.encode(want), "\(at) stored bytes are the mapped activity")
                        imports[key] = (id, bytes)
                    }
                case 6, 7: // a synced record arrives
                    let id = newSyncedId()
                    var r = syncedSource[rng.choose(syncedSource.count)]
                    r.id = id
                    let bytes = MatchRecordCodec.encode(r)
                    try store.put(id, bytes)
                    synced[id] = bytes
                case 8: // delete one import; its next import gets a new id
                    let keys = imports.keys.sorted()
                    if !keys.isEmpty {
                        let key = keys[rng.choose(keys.count)]
                        XCTAssertTrue(store.delete(imports.removeValue(forKey: key)!.id), at)
                        deletes += 1
                    }
                default: // reopen: no cached importRefs
                    store = MatchStore(io: io, log: log)
                    reopens += 1
                }
                check(store, io, lines, imports, synced, at)
            }
            check(MatchStore(io: io, log: log), io, lines, imports, synced, "seed=\(seed) final-reopen")
        }
        XCTAssertTrue(reimports > 100 && failedWrites > 10 && reopens > 20 && deletes > 20,
                      "coverage reimports=\(reimports) failed=\(failedWrites) reopens=\(reopens) deletes=\(deletes)")
    }

    private func check(_ store: MatchStore, _ io: StoreIo, _ lines: LogLines, _ imports: [String: (id: String, bytes: Data)],
                       _ synced: [String: Data], _ at: String) {
        let records = store.records()
        // Store listing: exactly the model's ids, sorted; nothing else and no leftover temp file.
        let want = (imports.values.map(\.id) + synced.keys).sorted()
        XCTAssertEqual(store.listIds(), want, "\(at) listing")
        XCTAssertEqual(records.map(\.id), want, "\(at) records")
        XCTAssertFalse(io.list().contains { $0.hasSuffix(FileStoreIo.tmpSuffix) }, "\(at) no tmp")
        XCTAssertEqual(io.list().count, imports.count + synced.count, "\(at) file count")
        for (fitId, v) in imports {
            // Exactly one Match per fitActivityId, with the id of the first import.
            XCTAssertEqual(records.filter { $0.importRef?.fitActivityId == fitId }.map(\.id), [v.id], "\(at) one Match for \(fitId)")
            XCTAssertEqual(store.findByFitActivityId(fitId), v.id, "\(at) find \(fitId)")
            // Content of the last import, byte for byte.
            XCTAssertEqual(store.getBytes(v.id), v.bytes, "\(at) content of last import \(fitId)")
        }
        for (id, bytes) in synced {
            XCTAssertEqual(store.getBytes(id), bytes, "\(at) synced untouched")
            XCTAssertNil(store.get(id)?.importRef, "\(at) synced has no importRef")
        }
        XCTAssertTrue(lines.with("W/MatchStore").isEmpty, "\(at) no skipped files \(lines.all)")
    }
}
