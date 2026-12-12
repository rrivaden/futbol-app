import Foundation

/// Which optional facts the session carries (Garmin `FieldSpec`): home/away score only when
/// score tracking is on at kickoff; ET length and Shootout Score only when Knockout is on at
/// kickoff. The other facts always exist.
public struct FieldSpec: Equatable, Sendable {
    public var scoreFields: Bool
    public var knockoutFields: Bool

    public init(scoreFields: Bool, knockoutFields: Bool) {
        self.scoreFields = scoreFields
        self.knockoutFields = knockoutFields
    }
}
