import Foundation

/// Match id from the kickoff `epochMs` the Core journals in its first entry, so a live Save and
/// a recovery after a kill between the Outbox write and the journal clear give the same
/// `<id>.json`.
///
/// RFC 9562 version 8 (custom) UUID: a fixed 8-byte app prefix, then the kickoff epoch ms as a
/// big-endian `Int64`, with the version and variant bits set. Design calls the id name-based;
/// version 8 is a deliberate deviation (phase 8 progress file, decision 6): Foundation on Linux
/// has no SHA-1 or MD5, and no `swift-crypto` dependency is wanted. The bytes of the epoch the
/// variant bits overwrite are 0 for every epoch before year 4000.
enum MatchIds {
    /// "futbolW8" with the version nibble in byte 6.
    private static let prefix: [UInt8] = [0x66, 0x75, 0x74, 0x62, 0x6f, 0x6c, 0x57, 0x38]

    static func fromKickoff(_ epochMs: Int64) -> UUID {
        var b = prefix
        let e = UInt64(bitPattern: epochMs)
        for i in 0..<8 { b.append(UInt8(truncatingIfNeeded: e >> (8 * UInt64(7 - i)))) }
        b[6] = (b[6] & 0x0f) | 0x80 // version 8
        b[8] = (b[8] & 0x3f) | 0x80 // RFC 9562 variant
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }

    /// The id as written in records and file names: lower case.
    static func string(_ id: UUID) -> String { id.uuidString.lowercased() }
}
