// Port of android/phone/src/test/kotlin/futbol/phone/fit/FitImporterTest.kt (task 9.31): size
// limit, bounded read, replace by `fitActivityId`, error mapping, toasts. The decoder is a fake
// (the FIT Swift SDK is Mac only); `FitFixturesTests` on the Mac decodes the real files.
import Foundation
import FutbolCore
import XCTest
@testable import FutbolPhone

/// Hand-built Garmin_App activities (Android `FitTestFiles.regulation`).
enum FitFiles {
    static let dev = 0
    /// FIT seconds of 2024-11-08 12:26:40 UTC.
    static let t0: Int64 = 1_100_000_000
    static func devs(_ p: [(Int, Int64)]) -> [FitActivity.DevKey: Int64] {
        var m: [FitActivity.DevKey: Int64] = [:]
        for (n, v) in p { m[FitActivity.DevKey(devIndex: dev, fieldNumber: n)] = v }
        return m
    }
    static let names: [(Int, String)] = [
        (0, "period"), (1, "stoppage_time"), (2, "half_length"), (3, "num_periods"), (4, "position"),
        (5, "home_score"), (6, "away_score"), (10, "playing_time"), (11, "sideline_time"),
        (12, "total_playing_time"), (13, "total_sideline_time"),
    ]
    static func records(_ fromS: Int64, _ toS: Int64, stepS: Int64 = 60) -> [FitRecord] {
        (0...((toS - fromS) / stepS)).map { i in
            FitRecord(
                timestamp: fromS + i * stepS, latSemicircles: 614_000_000 + Int32(i) * 100,
                lonSemicircles: -1_200_000 + Int32(i) * 150, distanceM: Double(i) * 100.0,
                heartRate: 140 + Int(i % 20), enhancedSpeedMps: 3.0 + Double(i % 5) / 10.0, gpsAccuracyM: 5.0
            )
        }
    }
    /// A two-half regulation Match with a score, as the Garmin_App writes it.
    static func regulation(home: Int64 = 2, away: Int64 = 1, serial: Int64 = 3_456_789_012, halfLength: Int64 = 45,
                           appId: String = FitImportMapper.garminAppId, fileType: Int = FitImportMapper.fileTypeActivity) -> FitActivity {
        FitActivity(
            fileId: FitActivity.FileId(type: fileType, manufacturer: 1, product: 4024, serialNumber: serial, timeCreated: t0 - 5),
            sessions: [FitSession(
                startTime: t0, totalElapsedTimeS: 6320.0, totalDistanceM: 9000.0, avgHr: 150, maxHr: 182,
                enhancedMaxSpeedMps: 7.4, totalCalories: 812.0,
                dev: devs([(2, halfLength), (3, 2), (4, 3), (5, home), (6, away), (12, 5350), (13, 60)])
            )],
            laps: [
                FitLap(startTime: t0, totalTimerTimeS: 3660.0, dev: devs([(0, 1), (1, 120), (10, 2700), (11, 60)])),
                FitLap(startTime: t0 + 3660, totalTimerTimeS: 2660.0, dev: devs([(0, 2), (1, 50), (10, 2650), (11, 0)])),
            ],
            records: records(t0, t0 + 6300),
            developerDataIds: [FitActivity.DevDataId(index: dev, applicationId: appId, applicationVersion: 17)],
            fieldDescriptions: names.map { FitActivity.FieldDescription(devIndex: dev, fieldNumber: $0.0, name: $0.1) }
        )
    }
}
/// Returns `result` for any bytes and counts the calls.
final class FakeFitDecoder: FitDecoding, @unchecked Sendable {
    private let lock = NSLock()
    private var _calls = 0
    var result: FitDecoded
    init(_ result: FitDecoded) {
        self.result = result
    }
    var calls: Int {
        lock.lock()
        defer { lock.unlock() }
        return _calls
    }
    func decode(_ bytes: Data) -> FitDecoded {
        lock.lock()
        defer { lock.unlock() }
        _calls += 1
        return result
    }
}
/// A `FitSource` over `bytes`; `declared` is what `URLResourceValues.fileSize` would say.
final class BytesFitSource: FitSource, @unchecked Sendable {
    let bytes: Data
    let declared: Int64?
    var failOpen = false
    private(set) var opened = 0
    init(_ bytes: Data, declared: Int64?? = .none) {
        self.bytes = bytes
        self.declared = declared ?? Int64(bytes.count)
    }
    func size() -> Int64? { declared }
    func open() throws -> FitStream {
        opened += 1
        if failOpen { throw StoreIoError(what: "no access") }
        return DataStream(bytes)
    }
    final class DataStream: FitStream {
        private var rest: Data
        init(_ d: Data) {
            rest = d
        }
        func read(max: Int) throws -> Data {
            let n = Swift.min(max, rest.count)
            let out = rest.prefix(n)
            rest = rest.dropFirst(n)
            return Data(out)
        }
        func close() {}
    }
}

@MainActor
final class FitImporterTests: XCTestCase {
    private let lines = LogLines()
    private let io = MemoryStoreIo()
    private lazy var store = MatchStore(io: io, log: lines.logger())
    private let fitBytes = Data(repeating: 7, count: 2000)

    private func run(_ a: FitActivity, _ src: BytesFitSource? = nil, limit: Int = FitImporter.defaultLimitBytes) async -> ImportResult {
        await run(.ok(a), src, limit: limit)
    }
    private func run(_ d: FitDecoded, _ src: BytesFitSource? = nil, limit: Int = FitImporter.defaultLimitBytes) async -> ImportResult {
        let importer = FitImporter(store: store, log: lines.logger(), decoder: FakeFitDecoder(d), limitBytes: limit)
        return await importer.import(src ?? BytesFitSource(fitBytes))
    }

    func testImportsAndStoresOnlyTheRecord() async throws {
        let r = await run(FitFiles.regulation())
        guard case .imported(let id, let replaced) = r else { return XCTFail("\(r)") }
        XCTAssertFalse(replaced)
        let m = try XCTUnwrap(store.get(id))
        XCTAssertEqual(m.app, "garmin")
        XCTAssertEqual(m.importRef?.fitActivityId, "1-4024-3456789012-\(FitFiles.t0 - 5)")
        XCTAssertEqual(m.score?.home, 2)
        // Nothing but the record: no Health queue or state file exists on iOS.
        XCTAssertEqual(io.list(), [id + MatchStore.json])
        XCTAssertNil(r.toastText)
    }

    func testReimportReplacesSameIdAtomically() async throws {
        guard case .imported(let first, _) = await run(FitFiles.regulation(home: 2, away: 1)) else { return XCTFail() }
        let again = await run(FitFiles.regulation(home: 3, away: 1))
        XCTAssertEqual(again, .imported(id: first, replaced: true))
        XCTAssertEqual(store.get(first)?.score?.home, 3)
        XCTAssertEqual(io.list(), [first + MatchStore.json])
        // Another FIT activity (other serial number) is a new Match.
        guard case .imported(let other, false) = await run(FitFiles.regulation(serial: 7)) else { return XCTFail() }
        XCTAssertNotEqual(first, other)
        XCTAssertEqual(store.records().count, 2)
    }

    func testReimportAfterDeleteGetsNewId() async throws {
        guard case .imported(let first, _) = await run(FitFiles.regulation()) else { return XCTFail() }
        XCTAssertTrue(store.delete(first))
        guard case .imported(let second, false) = await run(FitFiles.regulation()) else { return XCTFail() }
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(io.list(), [second + MatchStore.json])
    }

    func testDeclaredSizeOverLimitFailsWithoutReading() async {
        let src = BytesFitSource(Data(count: 10), declared: 1025)
        let d = FakeFitDecoder(.ok(FitFiles.regulation()))
        let r = await FitImporter(store: store, log: lines.logger(), decoder: d, limitBytes: 1024).import(src)
        XCTAssertEqual(r, .failed("too_large"))
        XCTAssertEqual(r.toastText, "Import failed")
        XCTAssertEqual(src.opened, 0)
        XCTAssertEqual(d.calls, 0)
    }

    func testUnknownOrWrongSizeIsStillBounded() async {
        let a = FitFiles.regulation()
        let r1 = await run(a, BytesFitSource(fitBytes, declared: .some(nil)), limit: 1024)
        XCTAssertEqual(r1, .failed("too_large"))
        let r2 = await run(a, BytesFitSource(fitBytes, declared: 100), limit: 1024)
        XCTAssertEqual(r2, .failed("too_large"))
        XCTAssertTrue(store.records().isEmpty)
        // Exactly at the limit passes the size step.
        let r3 = await run(a, BytesFitSource(fitBytes, declared: .some(nil)), limit: fitBytes.count)
        guard case .imported = r3 else { return XCTFail("\(r3)") }
    }

    func testReadBoundedStopsAtLimitPlusOne() throws {
        XCTAssertEqual(try FitImporter.readBounded(BytesFitSource.DataStream(Data(count: 1024)), 1024)?.count, 1024)
        XCTAssertNil(try FitImporter.readBounded(BytesFitSource.DataStream(Data(count: 1025)), 1024))
        XCTAssertEqual(try FitImporter.readBounded(BytesFitSource.DataStream(Data(count: 20_000)), 16_384 + 3)?.count, nil)
        XCTAssertEqual(try FitImporter.readBounded(BytesFitSource.DataStream(Data()), 1024), Data())
    }

    func testNotFutbol() async {
        let r = await run(FitFiles.regulation(appId: "00000000-0000-0000-0000-000000000000"))
        XCTAssertEqual(r, .notFutbol)
        XCTAssertEqual(r.toastText, "Not a Futbol activity")
        XCTAssertTrue(io.list().isEmpty)
    }

    func testMapperFailure() async {
        let r = await run(FitFiles.regulation(fileType: 5))
        XCTAssertEqual(r, .failed("map:file_type"))
        XCTAssertTrue(io.list().isEmpty)
    }

    func testDecoderAndOpenFailures() async {
        let r1 = await run(.failed("integrity"))
        XCTAssertEqual(r1, .failed("integrity"))
        let src = BytesFitSource(fitBytes)
        src.failOpen = true
        let r2 = await run(FitFiles.regulation(), src)
        XCTAssertEqual(r2, .failed("StoreIoError"))
        XCTAssertTrue(io.list().isEmpty)
    }

    func testValidatorRejectionLeavesStoreUnchanged() async throws {
        guard case .imported(let id, _) = await run(FitFiles.regulation()) else { return XCTFail() }
        let before = io.files
        // Half Length 70 maps but breaks the settings rule (1...60).
        let r = await run(FitFiles.regulation(home: 5, halfLength: 70))
        guard case .failed(let reason) = r else { return XCTFail("\(r)") }
        XCTAssertTrue(reason.hasPrefix("rule:"), reason)
        XCTAssertEqual(io.files, before)
        XCTAssertEqual(store.get(id)?.score?.home, 2)
    }

    func testWriteFailureKeepsOldMatch() async throws {
        guard case .imported(let id, _) = await run(FitFiles.regulation()) else { return XCTFail() }
        io.failWrites = true
        let r = await run(FitFiles.regulation(home: 4))
        XCTAssertEqual(r, .failed("StoreIoError"))
        XCTAssertEqual(store.get(id)?.score?.home, 2)
    }

    func testFileSourceReadsAFile() async throws {
        let dir = TempDir()
        defer { dir.remove() }
        let url = dir.file("a.fit")
        try fitBytes.write(to: url)
        let src = FileFitSource(url: url)
        XCTAssertEqual(src.size(), Int64(fitBytes.count))
        let s = try src.open()
        defer { s.close() }
        XCTAssertEqual(try FitImporter.readBounded(s, 4096), fitBytes)
        XCTAssertNil(FileFitSource(url: dir.file("missing.fit")).size())
        let r = await FitImporter(store: store, log: lines.logger(), decoder: FakeFitDecoder(.ok(FitFiles.regulation())))
            .import(FileFitSource(url: dir.file("missing.fit")))
        guard case .failed = r else { return XCTFail("\(r)") }
    }

    func testLogsCarryNoRecordContent() async {
        _ = await run(FitFiles.regulation())
        _ = await run(FitFiles.regulation(), BytesFitSource(Data(count: 10), declared: 1025), limit: 1024)
        _ = await run(FitFiles.regulation(home: 5, halfLength: 70))
        XCTAssertFalse(lines.all.isEmpty)
        XCTAssertTrue(lines.all.allSatisfy { !$0.contains("614") && !$0.contains("2-1") && !$0.contains("4024") }, "\(lines.all)")
    }
}
