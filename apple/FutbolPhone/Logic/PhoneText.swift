import Foundation
import FutbolCore
/// iOS_Companion texts with no Core `Strings` id (phase 9 plan D10; Android
/// `res/values/strings.xml`, phase 6 phone plan Q3). Every other text comes from
/// `Strings.text(id)` ("Settings", "No route", "Full time", "Imported from Garmin", ...). The
/// wording differs from Android only where iOS differs: the phone app has no Health access, the
/// watch app writes the workout to Health.
enum PhoneText {
    static let importFit = "Import FIT file"
    static let wholeMatch = "Whole match"
    static let live = "Live"
    static let privacy = "Privacy"
    static let delete = "Delete"
    static let cancel = "Cancel"
    static let noMatches = "No matches yet"
    static let matches = "Matches"
    static let deleteConfirmTitle = "Delete this match?"
    static let deleteConfirmText =
        "The match is removed from this phone only. The workout in Health is not touched."
    static let privacyText =
        "Futbol keeps your matches on this phone. The watch app saves each match as a workout in Health; "
        + "this phone app reads and writes nothing in Health, has no internet access and sends no data "
        + "anywhere except to your own watch."
    /// Every text, for the checks in `PhoneTextTests`.
    static let all: [String] = [
        importFit, wholeMatch, live, privacy, delete, cancel, noMatches, matches, deleteConfirmTitle,
        deleteConfirmText, privacyText,
    ]
}
