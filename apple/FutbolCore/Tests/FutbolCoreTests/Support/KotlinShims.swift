import Foundation
import XCTest
@testable import FutbolCore

// Test-only helpers that keep the ported tests close to their Garmin (and Android_Core) text:
// assertion functions with the JUnit names, a few collection and number helpers, and
// unlabeled overloads of Core calls. Nothing here is used by the Core.

// MARK: - Assertions

func assertEquals<T: Equatable>(_ expected: T, _ actual: T, _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(expected, actual, msg, file: file, line: line)
}

func assertEquals<T: Equatable>(_ expected: T?, _ actual: T?, _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(expected, actual, msg, file: file, line: line)
}

func assertEquals(_ expected: Double, _ actual: Double, _ tol: Double, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(expected, actual, accuracy: tol, file: file, line: line)
}

func assertEquals(_ expected: Double?, _ actual: Double?, _ tol: Double, file: StaticString = #filePath, line: UInt = #line) {
    guard let e = expected, let a = actual else {
        XCTAssertEqual(expected, actual, file: file, line: line)
        return
    }
    XCTAssertEqual(e, a, accuracy: tol, file: file, line: line)
}

func assertEquals<A: Equatable, B: Equatable>(_ expected: (A, B), _ actual: (A, B), _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(expected == actual, "\(expected) != \(actual) \(msg)", file: file, line: line)
}

func assertEquals<A: Equatable, B: Equatable>(_ expected: [(A, B)], _ actual: [(A, B)], _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(expected.count == actual.count && zip(expected, actual).allSatisfy { $0 == $1 }, "\(expected) != \(actual) \(msg)", file: file, line: line)
}

func assertNotEquals<T: Equatable>(_ a: T, _ b: T, _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertNotEqual(a, b, msg, file: file, line: line)
}

func assertContentEquals<T: Equatable>(_ a: [T], _ b: [T], _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a, b, msg, file: file, line: line)
}

func assertTrue(_ c: Bool, _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(c, msg, file: file, line: line)
}

func assertFalse(_ c: Bool, _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertFalse(c, msg, file: file, line: line)
}

func assertNull(_ v: Any?, _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(isNil(v), "expected nil, got \(String(describing: v)) \(msg)", file: file, line: line)
}

func assertNotNull(_ v: Any?, _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertFalse(isNil(v), "expected a value \(msg)", file: file, line: line)
}

/// Records a failure (JUnit `fail`). Unlike JUnit it returns; callers return after it.
func fail(_ msg: String = "failed", file: StaticString = #filePath, line: UInt = #line) {
    XCTFail(msg, file: file, line: line)
}

/// True for nil, also when wrapped in `Any`.
func isNil(_ v: Any?) -> Bool {
    guard let v else { return true }
    let m = Mirror(reflecting: v)
    if m.displayStyle == .optional { return m.children.isEmpty }
    return false
}

/// `String.format` with Java-style `%d`/`%s` arguments.
func kotlinFormat(_ f: String, _ args: CVarArg...) -> String { String(format: f, arguments: args) }

// MARK: - Untyped setting values (Garmin `Object?`, Kotlin `Any?`)

/// The `Stored` value of a test argument, as Kotlin types map (Int is 32-bit, Long is 64-bit):
/// Int that fits Int32 -> .int, larger -> .long, Int64 -> .long,
/// Bool -> .bool, String -> .text, Double/Float -> .double, nil -> nil.
func st(_ v: Any?) -> Stored? {
    guard let v, !isNil(v) else { return nil }
    let u: Any
    let m = Mirror(reflecting: v)
    if m.displayStyle == .optional, let first = m.children.first { u = first.value } else { u = v }
    switch u {
    case let s as Stored: return s
    case let b as Bool: return .bool(b)
    case let i as Int: return Stored.integer(Int64(i))
    case let i as Int64: return .long(i)
    case let i as Int32: return .int(i)
    case let d as Double: return .double(d)
    case let f as Float: return .double(Double(f))
    case let s as String: return .text(s)
    default: return .text("\(u)")
    }
}

extension SettingsModel {
    @discardableResult func setHalfLength(_ v: Any) -> Bool { setHalfLength(st(v)) }
    @discardableResult func setNumPeriods(_ v: Any, _ min: Int) -> Bool { setNumPeriods(st(v), min) }
    @discardableResult func setPosition(_ v: Any) -> Bool { setPosition(st(v)) }
    @discardableResult func setScoreEnabled(_ v: Any) -> Bool { setScoreEnabled(st(v)) }
    @discardableResult func setClockDown(_ v: Any) -> Bool { setClockDown(st(v)) }
    @discardableResult func setEtLength(_ v: Any) -> Bool { setEtLength(st(v)) }
    @discardableResult func setKnockout(_ v: Any) -> Bool { setKnockout(st(v)) }
    @discardableResult func setMaxHr(_ v: Any) -> Bool { setMaxHr(st(v)) }
    static func validHalfLength(_ v: Any) -> Bool { validHalfLength(st(v)) }
    static func validNumPeriods(_ v: Any, _ min: Int) -> Bool { validNumPeriods(st(v), min) }
    static func validPosition(_ v: Any) -> Bool { validPosition(st(v)) }
    static func validEtLength(_ v: Any, _ max: Int) -> Bool { validEtLength(st(v), max) }
    static func validMaxHr(_ v: Any) -> Bool { validMaxHr(st(v)) }
}

extension MatchController {
    convenience init(
        _ rec: RecorderPort, _ met: MetricsPort, _ gps: GpsPort, _ alr: AlertPort, _ time: TimeSource,
        _ settings: SettingsModel, _ journal: JournalPort, _ logger: Logger
    ) {
        self.init(recorder: rec, metrics: met, gps: gps, alerts: alr, time: time, settings: settings, journal: journal, logger: logger)
    }

    @discardableResult func applyHalfLength(_ v: Any) -> Bool { applyHalfLength(st(v)) }
    @discardableResult func applyEtLength(_ v: Any) -> Bool { applyEtLength(st(v)) }
    @discardableResult func applyKnockout(_ v: Any) -> Bool { applyKnockout(st(v)) }
    @discardableResult func applyNumPeriods(_ v: Any) -> Bool { applyNumPeriods(st(v)) }
    @discardableResult func applyPosition(_ v: Any) -> Bool { applyPosition(st(v)) }
    @discardableResult func applyMaxHr(_ v: Any) -> Bool { applyMaxHr(st(v)) }
    @discardableResult func applyScoreEnabled(_ v: Any) -> Bool { applyScoreEnabled(st(v)) }
    @discardableResult func applyClockDown(_ v: Any) -> Bool { applyClockDown(st(v)) }
    @discardableResult func restore(_ entries: [JournalEntry], _ now: Int64) -> Bool { restore(entries, now: now) }
}

extension MatchState {
    static func allows(_ s: Id, _ i: Intent, _ endReason: EndReason?) -> Bool { allows(s, i, endReason: endReason) }
}

extension InputPolicy {
    static func onTap(_ s: MatchState.Id, _ locked: Bool, _ page: Int, _ x: Int, _ y: Int, _ w: Int, _ h: Int, _ scoreOn: Bool) -> Action {
        onTap(s, locked: locked, page: page, x: x, y: y, w: w, h: h, scoreOn: scoreOn)
    }
    static func onSwipe(_ locked: Bool, _ dir: Int, _ page: Int, _ pageCount: Int) -> Int {
        onSwipe(locked: locked, dir: dir, page: page, pageCount: pageCount)
    }
    static func onBack(_ locked: Bool, _ s: MatchState.Id) -> Bool { onBack(locked: locked, s) }
}

extension Format {
    static func metric(_ v: Double?, _ d: Int) -> String { metric(v, decimals: d) }
    @_disfavoredOverload static func metric(_ v: Int?, _ d: Int) -> String { metric(v, decimals: d) }
    @_disfavoredOverload static func metric(_ v: Int64?, _ d: Int) -> String { metric(v, decimals: d) }
    @_disfavoredOverload static func metric(_ v: Float?, _ d: Int) -> String { metric(v.map(Double.init), decimals: d) }
    static func metric(_ v: Double?, _ d: Int, _ log: Logger?) -> String { metric(v, decimals: d, log: log) }
    @_disfavoredOverload static func metric(_ v: Float?, _ d: Int, _ log: Logger?) -> String { metric(v.map(Double.init), decimals: d, log: log) }
}

extension PeriodStats {
    init(_ period: Int) { self.init(period: period) }
}

extension PeriodStatsAccumulator {
    @discardableResult func restoreLastRecord(_ s: PeriodStats, _ samples: PeriodSamples?) -> Bool {
        restoreLastRecord(s, samples: samples)
    }
}

extension Labels {
    static func endHalfLabel(_ p: Int, _ n: Int, _ confirm: Bool) -> String { endHalfLabel(p, n, confirm: confirm) }
    static func endTextId(_ k: Periods.EndKind, _ prompt: Bool) -> String { endTextId(k, prompt: prompt) }
}

typealias FakeStore = MemoryStore

extension MemoryStore {
    var throwOnRead: Bool {
        get { unreadable }
        set { unreadable = newValue }
    }
}

extension FakeRecorder {
    var createdFields: FieldSpec? { createdSpec }
}

// MARK: - Collections and numbers

extension Array {
    var size: Int { count }
    var lastIndex: Int { count - 1 }
    func isNotEmpty() -> Bool { !isEmpty }
    func any(_ p: (Element) -> Bool) -> Bool { contains(where: p) }
    func any() -> Bool { !isEmpty }
    func all(_ p: (Element) -> Bool) -> Bool { allSatisfy(p) }
    func none(_ p: (Element) -> Bool) -> Bool { !contains(where: p) }
    func toList() -> [Element] { self }
    func toMutableList() -> [Element] { self }
    func lastOrNull() -> Element? { last }
    func firstOrNull() -> Element? { first }
    func firstOrNull(_ p: (Element) -> Bool) -> Element? { first(where: p) }
    func lastOrNull(_ p: (Element) -> Bool) -> Element? { last(where: p) }
    func getOrNull(_ i: Int) -> Element? { i >= 0 && i < count ? self[i] : nil }
    func subList(_ a: Int, _ b: Int) -> [Element] { Array(self[a..<b]) }
    func forEachIndexed(_ f: (Int, Element) -> Void) { for (i, x) in enumerated() { f(i, x) } }
    func mapIndexed<T>(_ f: (Int, Element) -> T) -> [T] { enumerated().map { f($0.offset, $0.element) } }
    func mapNotNull<T>(_ f: (Element) -> T?) -> [T] { compactMap(f) }
    func sumOf(_ f: (Element) -> Int) -> Int { reduce(0) { $0 + f($1) } }
    func sumOf(_ f: (Element) -> Int64) -> Int64 { reduce(0) { $0 + f($1) } }
    func sumOf(_ f: (Element) -> Double) -> Double { reduce(0) { $0 + f($1) } }
    func joinToString(_ sep: String = ", ", _ f: (Element) -> String = { "\($0)" }) -> String { map(f).joined(separator: sep) }
    func take(_ n: Int) -> [Element] { Array(prefix(n)) }
    func drop(_ n: Int) -> [Element] { Array(dropFirst(n)) }
    func withIndex() -> [(Int, Element)] { enumerated().map { ($0.offset, $0.element) } }
    mutating func add(_ x: Element) { append(x) }
    mutating func add(_ i: Int, _ x: Element) { insert(x, at: i) }
    mutating func removeAt(_ i: Int) -> Element { remove(at: i) }
    mutating func clear() { removeAll() }
    mutating func addAll(_ xs: [Element]) { append(contentsOf: xs) }
}

extension Array where Element: Equatable {
    func indexOf(_ x: Element) -> Int { firstIndex(of: x) ?? -1 }
    func distinct() -> [Element] {
        var out: [Element] = []
        for x in self where !out.contains(x) { out.append(x) }
        return out
    }
    func toSet() -> [Element] { distinct() }
}

extension Array where Element: Comparable {
    func maxOrNull() -> Element? { self.max() }
    func minOrNull() -> Element? { self.min() }
}

extension Array where Element: Numeric {
    func sum() -> Element { reduce(0, +) }
}

extension Array {
    func maxOf<T: Comparable>(_ f: (Element) -> T) -> T { map(f).max()! }
    func minOf<T: Comparable>(_ f: (Element) -> T) -> T { map(f).min()! }
    func maxOfOrNull<T: Comparable>(_ f: (Element) -> T) -> T? { map(f).max() }
    func sortedBy<T: Comparable>(_ f: (Element) -> T) -> [Element] {
        enumerated().sorted { f($0.element) != f($1.element) ? f($0.element) < f($1.element) : $0.offset < $1.offset }.map(\.element)
    }
}

func += <T>(lhs: inout [T], rhs: T) { lhs.append(rhs) }

extension Int {
    func toLong() -> Int64 { Int64(self) }
    func toInt() -> Int { self }
    func toDouble() -> Double { Double(self) }
    func toFloat() -> Double { Double(self) }
    func coerceAtLeast(_ v: Int) -> Int { Swift.max(self, v) }
    func coerceAtMost(_ v: Int) -> Int { Swift.min(self, v) }
    func coerceIn(_ lo: Int, _ hi: Int) -> Int { Swift.min(Swift.max(self, lo), hi) }
}

extension Int64 {
    func toLong() -> Int64 { self }
    func toInt() -> Int { Int(self) }
    func toDouble() -> Double { Double(self) }
    func coerceAtLeast(_ v: Int64) -> Int64 { Swift.max(self, v) }
    func coerceAtMost(_ v: Int64) -> Int64 { Swift.min(self, v) }
    func coerceIn(_ lo: Int64, _ hi: Int64) -> Int64 { Swift.min(Swift.max(self, lo), hi) }
}

extension Double {
    func toInt() -> Int { Int(self) }
    func toLong() -> Int64 { Int64(self) }
    func toDouble() -> Double { self }
    func toFloat() -> Double { self }
}

func maxOf<T: Comparable>(_ a: T, _ b: T) -> T { Swift.max(a, b) }
func minOf<T: Comparable>(_ a: T, _ b: T) -> T { Swift.min(a, b) }

// MARK: - Kotlin scope functions

protocol KotlinScope {}

extension KotlinScope {
    @discardableResult func also(_ f: (Self) -> Void) -> Self {
        f(self)
        return self
    }
    func let_<R>(_ f: (Self) -> R) -> R { f(self) }
}

extension SettingsModel: KotlinScope {}
extension MemoryStore: KotlinScope {}
extension FakeRecorder: KotlinScope {}
extension FakeMetrics: KotlinScope {}
extension FakeJournal: KotlinScope {}
extension FakeTime: KotlinScope {}
extension MatchController: KotlinScope {}
extension Shootout: KotlinScope {}
extension PeriodStatsAccumulator: KotlinScope {}

/// `Stored.Int(v)` of the Kotlin tests.
func sInt(_ v: Int) -> Stored { .int(Int32(v)) }

extension Dictionary {
    mutating func put(_ k: Key, _ v: Value) { self[k] = v }
    func containsKey(_ k: Key) -> Bool { self[k] != nil }
    func getValue(_ k: Key) -> Value { self[k]! }
    var size: Int { count }
}

extension Set {
    var size: Int { count }
}

// MARK: - Mixed Int / Int64 (Kotlin Int and Long mix freely through widening)

func + (a: Int64, b: Int) -> Int64 { a + Int64(b) }
func + (a: Int, b: Int64) -> Int64 { Int64(a) + b }
func - (a: Int64, b: Int) -> Int64 { a - Int64(b) }
func - (a: Int, b: Int64) -> Int64 { Int64(a) - b }
func * (a: Int64, b: Int) -> Int64 { a * Int64(b) }
func * (a: Int, b: Int64) -> Int64 { Int64(a) * b }
func < (a: Int64, b: Int) -> Bool { a < Int64(b) }
func < (a: Int, b: Int64) -> Bool { Int64(a) < b }
func > (a: Int64, b: Int) -> Bool { a > Int64(b) }
func > (a: Int, b: Int64) -> Bool { Int64(a) > b }
func <= (a: Int64, b: Int) -> Bool { a <= Int64(b) }
func <= (a: Int, b: Int64) -> Bool { Int64(a) <= b }
func >= (a: Int64, b: Int) -> Bool { a >= Int64(b) }
func >= (a: Int, b: Int64) -> Bool { Int64(a) >= b }
func == (a: Int64, b: Int) -> Bool { a == Int64(b) }
func == (a: Int, b: Int64) -> Bool { Int64(a) == b }
func != (a: Int64, b: Int) -> Bool { a != Int64(b) }
func != (a: Int, b: Int64) -> Bool { Int64(a) != b }
func == (a: Int64?, b: Int) -> Bool { a == Int64(b) }
func == (a: Int?, b: Int64) -> Bool { a.map(Int64.init) == b }

func assertEquals(_ expected: Int, _ actual: Int64, _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(Int64(expected), actual, msg, file: file, line: line)
}
func assertEquals(_ expected: Int64, _ actual: Int, _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(expected, Int64(actual), msg, file: file, line: line)
}
func assertEquals(_ expected: Int, _ actual: Int64?, _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(Int64(expected), actual, msg, file: file, line: line)
}
func assertEquals(_ expected: Int64?, _ actual: Int?, _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(expected, actual.map(Int64.init), msg, file: file, line: line)
}

extension FakeTime {
    convenience init(_ startMs: Int) { self.init(Int64(startMs)) }
    func advance(_ ms: Int) { advance(Int64(ms)) }
}

extension ControllerRig {
    func run(_ ms: Int) { run(Int64(ms)) }
}

extension Format {
    @_disfavoredOverload static func mmss(_ ms: Int?) -> String { mmss(ms.map(Int64.init)) }
    static func plusMmss(_ ms: Int) -> String { plusMmss(Int64(ms)) }
    static func displayClockMs(_ c: Int, _ h: Int, _ d: Bool) -> Int64 { displayClockMs(Int64(c), Int64(h), d) }
    static func isCountingDown(_ c: Int, _ h: Int, _ d: Bool) -> Bool { isCountingDown(Int64(c), Int64(h), d) }
}

extension Optional {
    func let_<R>(_ f: (Wrapped) -> R) -> R? { map(f) }
}

extension String: KotlinScope {}
extension Int: KotlinScope {}
extension Int64: KotlinScope {}

extension CaseIterable {
    static func values() -> [Self] { Array(allCases) }
}

/// Kotlin `Regex` on NSRegularExpression.
final class Regex: @unchecked Sendable {
    let re: NSRegularExpression
    init(_ p: String) {
        // Test patterns are constants; a bad one is a test bug.
        // swiftlint:disable:next force_try
        re = try! NSRegularExpression(pattern: p)
    }
    func matches(_ s: String) -> Bool {
        let r = NSRange(s.startIndex..., in: s)
        guard let m = re.firstMatch(in: s, range: r) else { return false }
        return m.range == r
    }
    func containsMatchIn(_ s: String) -> Bool { re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
}

func check(_ c: Bool, _ msg: () -> String = { "check failed" }, file: StaticString = #filePath, line: UInt = #line) {
    if !c { XCTFail(msg(), file: file, line: line) }
}

func require(_ c: Bool, _ msg: () -> String = { "require failed" }, file: StaticString = #filePath, line: UInt = #line) {
    if !c { XCTFail(msg(), file: file, line: line) }
}

func error(_ msg: String) -> Never { fatalError(msg) }

extension FieldSpec {
    init(_ s: Bool, _ k: Bool) { self.init(scoreFields: s, knockoutFields: k) }
}

extension MatchFacts {
    init(
        _ period: Int, _ stoppageSec: Int, _ lapPlayingSec: Int, _ lapSidelineSec: Int, _ totalPlayingSec: Int,
        _ totalSidelineSec: Int, _ halfLen: Int, _ numPeriods: Int, _ position: Int, _ home: Int?, _ away: Int?,
        _ etLen: Int?, _ penHome: Int?, _ penAway: Int?
    ) {
        self.init(
            period: period, stoppageSec: stoppageSec, lapPlayingSec: lapPlayingSec, lapSidelineSec: lapSidelineSec,
            totalPlayingSec: totalPlayingSec, totalSidelineSec: totalSidelineSec, halfLen: halfLen,
            numPeriods: numPeriods, position: position, home: home, away: away, etLen: etLen, penHome: penHome,
            penAway: penAway
        )
    }
}

extension Float {
    static let NEGATIVE_INFINITY = -Float.infinity
    static let POSITIVE_INFINITY = Float.infinity
    static let NaN = Float.nan
}

// Kotlin string concatenation with any value.
func + (a: String, b: Int) -> String { a + String(b) }
func + (a: String, b: Int64) -> String { a + String(b) }
func + (a: String, b: Bool) -> String { a + String(b) }
func + (a: String, b: Double) -> String { a + String(b) }
func + (a: String, b: Any?) -> String { a + (b.map { "\($0)" } ?? "null") }

/// Kotlin list equality on untyped values: compared by their printed form.
func == (a: [Any?], b: [Any?]) -> Bool { a.count == b.count && "\(a)" == "\(b)" }
func != (a: [Any?], b: [Any?]) -> Bool { !(a == b) }
func == (a: [Any], b: [Any]) -> Bool { a.count == b.count && "\(a)" == "\(b)" }
func != (a: [Any], b: [Any]) -> Bool { !(a == b) }

func assertEquals(_ expected: [Any?], _ actual: [Any?], _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(expected == actual, "\(expected) != \(actual) \(msg)", file: file, line: line)
}
func assertEquals(_ expected: [Any], _ actual: [Any], _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(expected == actual, "\(expected) != \(actual) \(msg)", file: file, line: line)
}

func + <T>(a: [T], b: T) -> [T] { a + [b] }

extension String {
    func startsWith(_ p: String) -> Bool { hasPrefix(p) }
    func endsWith(_ p: String) -> Bool { hasSuffix(p) }
    func substring(_ from: Int) -> String { String(dropFirst(from)) }
    func substring(_ from: Int, _ to: Int) -> String { String(dropFirst(from).prefix(to - from)) }
    func contains(_ s: String) -> Bool { range(of: s) != nil }
    var length: Int { count }
}

// Kotlin smart casts: after a nil check the value is used as non-optional.
func < (a: Int?, b: Int) -> Bool { a! < b }
func > (a: Int?, b: Int) -> Bool { a! > b }
func <= (a: Int?, b: Int) -> Bool { a! <= b }
func >= (a: Int?, b: Int) -> Bool { a! >= b }
func - (a: Int?, b: Int) -> Int { a! - b }
func + (a: Int?, b: Int) -> Int { a! + b }
func += (a: inout Int64, b: Int) { a += Int64(b) }
func -= (a: inout Int64, b: Int) { a -= Int64(b) }
extension Array {
    subscript(i: Int?) -> Element { self[i!] }
}

func MutableList<T>(_ n: Int, _ f: (Int) -> T) -> [T] { (0..<n).map(f) }
func List<T>(_ n: Int, _ f: (Int) -> T) -> [T] { (0..<n).map(f) }

extension Sequence {
    func firstOrNull(_ p: (Element) -> Bool) -> Element? { first(where: p) }
    func any(_ p: (Element) -> Bool) -> Bool { contains(where: p) }
    func toList() -> [Element] { Array(self) }
}

extension Character {
    var code: Int { Int(unicodeScalars.first?.value ?? 0) }
}

/// Kotlin `StringBuilder`.
final class StringBuilder: CustomStringConvertible {
    private(set) var text: String
    init(_ s: String = "") { text = s }
    @discardableResult func append(_ v: Any) -> StringBuilder {
        text += "\(v)"
        return self
    }
    var description: String { text }
    var length: Int { text.count }
}

extension Array {
    func filterNot(_ p: (Element) -> Bool) -> [Element] { filter { !p($0) } }
    func filterIsInstance<T>(_ t: T.Type) -> [T] { compactMap { $0 as? T } }
}

/// The global `fail`, for code with a local `fail` helper.
func xfail(_ msg: String, file: StaticString = #filePath, line: UInt = #line) { XCTFail(msg, file: file, line: line) }
extension ControllerRig: KotlinScope {}

func assertEquals<A: Equatable, B: Equatable, C: Equatable>(_ expected: (A, B, C), _ actual: (A, B, C), _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(expected == actual, "\(expected) != \(actual) \(msg)", file: file, line: line)
}
func assertEquals<A: Equatable, B: Equatable, C: Equatable>(_ expected: (A?, B?, C?), _ actual: (A?, B?, C?), _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(expected.0 == actual.0 && expected.1 == actual.1 && expected.2 == actual.2, "\(expected) != \(actual) \(msg)", file: file, line: line)
}

/// Kotlin `run { ... }`: the block's value.
func run<T>(_ f: () -> T) -> T { f() }

extension Dictionary {
    func toMap() -> [Key: Value] { self }
}

/// Kotlin string-template form of a value: nil is "null" and optionals print unwrapped.
func ks(_ v: Any?) -> String {
    guard let v else { return "null" }
    let m = Mirror(reflecting: v)
    if m.displayStyle == .optional {
        guard let c = m.children.first else { return "null" }
        return ks(c.value)
    }
    return "\(v)"
}
