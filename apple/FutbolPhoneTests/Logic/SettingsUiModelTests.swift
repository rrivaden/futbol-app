// Task 9.29: settings rows from Strings and MenuModel, ranges from SettingsModel.
import FutbolCore
import XCTest
@testable import FutbolPhone

final class SettingsUiModelTests: XCTestCase {
    func testRowsFromTheDefaults() {
        let rows = SettingsUiModel.rows(SettingsSync.defaults)
        XCTAssertEqual(rows.map(\.key), ["halfLen", "etLen", "position", "scoreOn", "clockDown", "knockout", "maxHr"])
        XCTAssertEqual(rows.map(\.label), ["HalfLength", "EtLength", "Position", "ScoreTracking", "CountDown", "Knockout", "MaxHr"].map { Strings.text($0) })
        XCTAssertEqual(rows[0].value, MenuModel.minLabel(45))
        XCTAssertEqual(rows[1].value, MenuModel.minLabel(15))
        XCTAssertEqual(rows[2].value, MenuModel.positionLabel(0))
        XCTAssertEqual(rows[3].toggle, true)
        XCTAssertEqual(rows[5].toggle, false)
        XCTAssertNil(rows[3].value)
        XCTAssertNil(rows[0].toggle)
        XCTAssertEqual(rows[6].value, Strings.text("MaxHrOff"))
    }

    func testChoicesFollowSettingsModelRanges() {
        var v = SettingsSync.defaults
        v.updateValue(.int(20), forKey: "halfLen")
        XCTAssertEqual(SettingsUiModel.choices("halfLen", v).count, 60)
        let et = SettingsUiModel.choices("etLen", v)
        XCTAssertEqual(et.count, 20, "ET Length at most the shown Half Length")
        XCTAssertEqual(et.last?.value, .int(20))
        XCTAssertEqual(SettingsUiModel.choices("position", v).map(\.label), (0...4).map { MenuModel.positionLabel($0) })
        let hr = SettingsUiModel.choices("maxHr", v)
        XCTAssertEqual(hr.first, SettingsUiModel.Choice(value: nil, label: Strings.text("MaxHrOff")))
        XCTAssertEqual(hr.count, 1 + SettingsModel.maxHrMax - SettingsModel.maxHrMin + 1)
        XCTAssertEqual(hr.last?.value, .int(Int32(SettingsModel.maxHrMax)))
        XCTAssertTrue(SettingsUiModel.choices("scoreOn", v).isEmpty)
        for c in SettingsUiModel.choices("halfLen", v) { XCTAssertTrue(SettingsModel.validHalfLength(c.value)) }
        for c in hr { XCTAssertTrue(SettingsModel.validMaxHr(c.value)) }
    }
}
