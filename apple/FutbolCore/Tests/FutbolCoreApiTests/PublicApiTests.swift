import FutbolCore
import XCTest

// Uses only the public API (plain `import FutbolCore`, no @testable): if something phase 8
// needs is internal, this target does not compile (plan section 2 "Access control").

private final class ApiTime: TimeSource {
    var now: Int64 = 0
    func nowMs() -> Int64 { now }
    func epochMs() -> Int64 { 1_793_000_000_000 + now }
}

private final class ApiMetrics: MetricsPort {
    func read() -> MetricsSnapshot { MetricsSnapshot(elapsedTimeMs: 0, hr: 120) }
}

private final class ApiRecorder: RecorderPort {
    var facts: MatchFacts?
    var recording = false
    func create(_ spec: FieldSpec) -> Bool {
        recording = true
        return true
    }
    func start() {}
    func stop() {}
    func addLap() {}
    func updateFacts(_ facts: MatchFacts) { self.facts = facts }
    func save() -> Bool { true }
    func discard() -> Bool { true }
    func isRecording() -> Bool { recording }
}

private final class ApiGps: GpsPort {
    func enable() {}
    func disable() {}
}

private final class ApiAlerts: AlertPort {
    func endOfHalf() {}
    func goalTick() {}
    func shootoutDecided() {}
    func sideline(_ on: Bool) {}
}

private final class ApiStore: KeyValueStore {
    var data: [String: Stored] = [:]
    func get(_ key: String) -> Stored? { data[key] }
    func set(_ key: String, _ value: Stored) -> Bool {
        data[key] = value
        return true
    }
}

private final class ApiJournal: JournalPort {
    var entries: [JournalEntry] = []
    func append(_ entry: JournalEntry) -> Bool {
        entries.append(entry)
        return true
    }
    func readAll() -> [JournalEntry]? { entries }
    func clear() { entries.removeAll() }
}

private final class ApiLogger: Logger {
    func e(_ tag: String, _ msg: String) {}
    func w(_ tag: String, _ msg: String) {}
    func i(_ tag: String, _ msg: String) {}
    func d(_ tag: String, _ msg: String) {}
}

final class PublicApiTests: XCTestCase {
    private func makeController(_ journal: ApiJournal, _ time: ApiTime, _ rec: ApiRecorder) -> (MatchController, SettingsModel) {
        let settings = SettingsModel(ApiStore())
        settings.load()
        let c = MatchController(
            recorder: rec, metrics: ApiMetrics(), gps: ApiGps(), alerts: ApiAlerts(), time: time,
            settings: settings, journal: journal, logger: ApiLogger()
        )
        return (c, settings)
    }

    func testControllerKickoffAndTick() {
        let time = ApiTime()
        let rec = ApiRecorder()
        let journal = ApiJournal()
        let (c, _) = makeController(journal, time, rec)
        c.onButton()
        time.now = 1000
        c.tick()
        XCTAssertEqual(c.getState(), MatchState.Id.playing)
        XCTAssertEqual(c.clockMs(), 1000)
        XCTAssertEqual(rec.facts?.period, 1)
        XCTAssertEqual(journal.entries.first?.op, "button")
        XCTAssertTrue(MatchState.allows(.saveMenu, .resume, endReason: .stopped))
        XCTAssertEqual(Format.mmss(65_000), "01:05")
        XCTAssertEqual(HrZones.fromMaxHr(200)?.last, 200)
    }

    func testJournalCodecAndRestore() throws {
        let time = ApiTime()
        let journal = ApiJournal()
        let (c, _) = makeController(journal, time, ApiRecorder())
        c.onButton()
        time.now = 5000
        c.onGoal(true)
        let lines = journal.entries.map(JournalCodec.encode)
        let decoded = try lines.map(JournalCodec.decode)
        XCTAssertEqual(decoded, journal.entries)
        let (c2, _) = makeController(ApiJournal(), time, ApiRecorder())
        XCTAssertTrue(c2.restore(decoded, now: 6000))
        XCTAssertEqual(c2.homeScore(), 1)
        XCTAssertTrue(c2.endRecovered(clearJournal: false))
        XCTAssertEqual(c2.endReason(), .stopped)
    }

    func testRecordAndPresenters() throws {
        let time = ApiTime()
        let (c, settings) = makeController(ApiJournal(), time, ApiRecorder())
        c.onButton()
        time.now = 60_000
        c.tick()
        let page = DataPageModel.build(c, settings, distUnits: .metric)
        XCTAssertEqual(page.primary.presentFields()["clockText"], PresentValue.text(page.primary.clockText))
        XCTAssertNotNil(MenuModel.matchMenu(c, settings)?.presentFields()["items"])
        c.onButton()
        c.onStopTapped()
        let rec = try XCTUnwrap(MatchRecordBuilder.build(controller: c, id: UUID(), appVersion: "0.1.0", route: [], hr: []))
        XCTAssertEqual(MatchRecordValidator.validate(MatchRecordCodec.encode(rec)), MatchRecordValidation.valid)
        XCTAssertEqual(MatchRecordCodec.decode(MatchRecordCodec.encode(rec)), .ok(rec))
        XCTAssertFalse(MenuModel.saveMenu(c).items.isEmpty)
        let stored = SummaryModel.fromRecord(rec, distUnits: .metric, speedUnits: .statute)
        XCTAssertEqual(stored.pages.count, 1 + rec.periods.count)
        XCTAssertEqual(SummaryModel.fromRecord(rec).pages.first?.variantName, "TotalsPage")
        XCTAssertEqual(Strings.text("NoRoute"), "No route")
        XCTAssertEqual(Theme.zoneColor(nil), Theme.Role.muted)
        XCTAssertTrue(OverlayEvents().poll(c).isEmpty)
    }

    func testSettingsPush() {
        let settings = SettingsModel(ApiStore())
        settings.load()
        var phone = SettingsPushMerge.merge(nil, SettingsPushMerge.Edit("halfLen", .int(40), 10))
        phone = SettingsPushMerge.merge(phone, SettingsPush(5, ["maxHr": nil]))
        let bytes = SettingsPushCodec.encodePush(phone)
        guard case .ok(let p) = SettingsPushCodec.decodePush(bytes, ApiLogger()) else { return XCTFail("push rejected") }
        XCTAssertEqual(p.seq, 10)
        let watch = PendingSettings(ApiLogger(), pending: nil, appliedSeq: 0)
        XCTAssertTrue(watch.onPush(p))
        watch.onWatchChange("maxHr")
        XCTAssertEqual(watch.pending()?.values.count, 1)
        let applied = watch.apply(settings, .preMatch, journalEmpty: true)
        XCTAssertEqual(applied?.appliedSeq, 10)
        XCTAssertEqual(applied?.ignored, [])
        XCTAssertEqual(watch.appliedSeq(), 10)
        let report = PendingSettings.report(settings, watch.appliedSeq())
        XCTAssertEqual(report, applied?.report)
        guard case .ok(let r) = SettingsPushCodec.decodeReport(SettingsPushCodec.encodeReport(report)) else { return XCTFail("report rejected") }
        XCTAssertEqual(r.values.count, SettingsPushCodec.reportKeys.count)
        XCTAssertNil(SettingsPushMerge.afterReport(phone, r.appliedSeq))
        XCTAssertEqual(SettingsPushCodec.decodePush(Data("[]".utf8)), .rejected("json"))
        XCTAssertEqual(SettingsPushCodec.maxBytes, 1024)
        XCTAssertEqual(SettingsPushCodec.pushKeys.count, 7)
    }

    func testLiveStatus() {
        let time = ApiTime()
        let (c, settings) = makeController(ApiJournal(), time, ApiRecorder())
        let sched = LiveScheduler()
        sched.onLease(true, 0)
        XCTAssertTrue(sched.leaseValid(0))
        c.onButton()
        time.now = 1000
        c.tick()
        XCTAssertTrue(c.clockRunning())
        guard let seq = sched.poll(LiveScheduler.Snapshot.of(c), time.now) else { return XCTFail("no send") }
        let status = LiveStatusBuilder.build(c, settings, seq: seq)
        XCTAssertEqual(status.seq, 1)
        XCTAssertEqual(status.hr, 120)
        let bytes = LiveStatusCodec.encode(status)
        XCTAssertLessThanOrEqual(bytes.count, LiveStatusCodec.maxBytes)
        XCTAssertEqual(LiveStatusCodec.decode(bytes), .ok(status))
        XCTAssertEqual(LiveStatusCodec.decode(Data("[]".utf8)), .rejected("json"))
        let view = LiveView.present(status, 500, .metric)
        XCTAssertTrue(view.connected)
        XCTAssertEqual(view.periodLabel, "1H")
        XCTAssertEqual(view.shownClockMs, 1500)
        XCTAssertFalse(LiveView.present(status, LiveView.timeoutMs).connected)
        XCTAssertEqual(LiveView.present(nil, 0).notConnectedText, Strings.text("WatchNotConnected"))
        let manual = LiveStatus(2, .halftime, 1, 60_000, false, false, 60_000, 0, nil, nil, 60_000, true, nil, nil)
        XCTAssertEqual(LiveStatusCodec.decode(LiveStatusCodec.encode(manual)), .ok(manual))
        XCTAssertEqual(LiveScheduler.Snapshot(.playing, 0, 0, true, 1, true, 0).kicks, 0)
        XCTAssertEqual(LiveScheduler.leaseMs, 30_000)
        XCTAssertEqual(LiveScheduler.cadenceMs, 10_000)
    }

    func testHeatMap() {
        let period = MatchRecord.Period(
            period: 1, kickoffEpochMs: 0, endEpochMs: 10_000, durationMs: 10_000, stoppageMs: 0, playingMs: 10_000, sidelineMs: 0
        )
        let rec = MatchRecord(
            id: "00000000-0000-4000-8000-000000000001", app: MatchRecord.App.watchos.rawValue, appVersion: nil,
            startEpochMs: 0, endEpochMs: 10_000, endReason: nil,
            settings: MatchRecord.Settings(halfLen: 45, numPeriods: 2, etLen: 15, knockoutAtKickoff: false, scoreOn: true, position: 0),
            periods: [period], totals: MatchRecord.Totals(playingMs: 0, sidelineMs: 0, elapsedMs: 0), score: nil, shootout: nil,
            route: [RoutePoint(epochMs: 1000, lat: 51.5, lon: -0.1, accuracyM: nil, speedMps: nil)], hr: []
        )
        guard case .grid(let g) = HeatMap.compute(rec, HeatMap.Selection.whole) else { return XCTFail("no grid") }
        XCTAssertEqual([g.cos, g.sin, g.uMin, g.vMin, g.width, g.height], [HeatMap.scale, 0, -1000, -650, 2000, 1300])
        XCTAssertEqual(g.counts.count, HeatMap.rows)
        XCTAssertEqual(g.counts[8].count, HeatMap.cols)
        XCTAssertEqual(g.counts[8][12], 1)
        XCTAssertEqual(g.max, 1)
        XCTAssertEqual(g.intensity[8][12], 255)
        XCTAssertEqual(HeatMap.compute(rec, .period(2)), HeatMapModel.noRoute)
        XCTAssertEqual(HeatMath.roundHalfAway(-2.5), -3)
        XCTAssertEqual(HeatMath.roundDiv(-15, 10), -1)
        XCTAssertEqual(HeatMath.floorDiv(-3, 2), -2)
        let manual = HeatMapModel.Grid(cos: 1, sin: 0, uMin: 0, vMin: 0, width: 1, height: 1, counts: [], max: 0, intensity: [])
        XCTAssertNotEqual(HeatMapModel.grid(manual), .noRoute)
    }
    func testFitImport() {
        let dev = 0
        func k(_ n: Int) -> FitActivity.DevKey { FitActivity.DevKey(devIndex: dev, fieldNumber: n) }
        let t0: Int64 = 1_100_000_000
        let activity = FitActivity(
            fileId: FitActivity.FileId(type: FitImportMapper.fileTypeActivity, manufacturer: 1, product: 2, serialNumber: 3, timeCreated: t0),
            sessions: [FitSession(
                startTime: t0, totalElapsedTimeS: 610, dev: [k(FitImportMapper.fHalfLength): 10, k(FitImportMapper.fNumPeriods): 2, k(FitImportMapper.fPosition): 0]
            )],
            laps: [FitLap(startTime: t0, totalTimerTimeS: 600, dev: [k(FitImportMapper.fPeriod): 1])],
            records: [FitRecord(timestamp: t0 + 1, latSemicircles: 1 << 30, lonSemicircles: 0, heartRate: 150, gpsAccuracyM: 5)],
            developerDataIds: [FitActivity.DevDataId(index: dev, applicationId: FitImportMapper.garminAppId, applicationVersion: 3)],
            fieldDescriptions: [
                FitActivity.FieldDescription(devIndex: dev, fieldNumber: FitImportMapper.fHalfLength, name: "half_length"),
                FitActivity.FieldDescription(devIndex: dev, fieldNumber: FitImportMapper.fPeriod, name: "period"),
            ]
        )
        XCTAssertEqual(FitImportMapper.futbolDevIndex(activity), dev)
        guard case .mapped(let r) = FitImportMapper.map(activity, "11111111-2222-4333-8444-555555555555") else { return XCTFail("not mapped") }
        XCTAssertEqual(MatchRecordValidator.validate(MatchRecordCodec.encode(r)), .valid)
        XCTAssertEqual(r.importRef?.fitActivityId, "1-2-3-\(t0)")
        XCTAssertEqual(r.route.first?.lat, 90)
        XCTAssertEqual(r.startEpochMs, FitImportMapper.epochMs(t0))
        XCTAssertEqual(FitImportMapper.degrees(0), 0)
        XCTAssertEqual(FitImportMapper.fitEpochOffsetS, 631_065_600)
        var other = activity
        other.developerDataIds = []
        XCTAssertEqual(FitImportMapper.map(other, nil), .notFutbol)
        other.fileId.type = nil
        XCTAssertEqual(FitImportMapper.map(other, nil, newId: { "x" }), .failed(reason: "file_type"))
        XCTAssertEqual(Strings.text("ImportFailed"), "Import failed")
        XCTAssertEqual(Strings.text("NotFutbolActivity"), "Not a Futbol activity")
        XCTAssertEqual(Strings.text("ImportedFromGarmin"), "Imported from Garmin")
    }
}
