import Accelerate
import Foundation

/// How a vector an embedding model made is kept, and how a text is told to have changed: the one way of both for
/// everything that is searched by meaning, the chats (`MeaningIndex`) and the passages of reference files
/// (`PassageIndex`).
enum MeaningVector {
    /// What a number of a vector of length one is multiplied by to be kept as a byte.
    static let scale: Float = 127

    /// A number that is the same for the same words on every launch (FNV-1a), which the system's own hashing is not.
    static func fingerprint(_ text: String) -> UInt64 {
        text.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01b3 }
    }

    /// What the address of a chat server comes to, for an index to say where it was made without keeping the
    /// address: the fingerprint of the address exactly as the server is asked at it.
    static func server(at baseURL: URL) -> UInt64 {
        fingerprint(baseURL.absoluteString)
    }

    /// A vector as it is kept: brought to length one, each number as a byte. `nil` for one with no length or with
    /// something in it that is not a number.
    static func stored(_ vector: [Float]) -> [Int8]? {
        unit(vector).map { unit in unit.map { Int8(($0 * scale).rounded()) } }
    }

    /// The vector brought to length one; `nil` for one with no length or with something in it that is not a number.
    static func unit(_ vector: [Float]) -> [Float]? {
        let length = vDSP.sumOfSquares(vector).squareRoot()
        guard length.isFinite, length > 0 else {
            return nil
        }
        return vDSP.divide(vector, length)
    }

    /// How alike each of the kept vectors is to a vector of length one, from -1 to 1: the cosine of the angle
    /// between them. The kept vectors stand one after another in `stored`, each as long as `unit`.
    ///
    /// - Parameters:
    ///   - rows: Room for the kept vectors widened to numbers, at least as many as `stored` holds.
    ///   - scores: Room for one score for each kept vector; those beyond `count` are left as they were.
    /// - Returns: How many vectors were scored.
    @discardableResult
    static func score(_ stored: [Int8], against unit: [Float], rows: inout [Float], scores: inout [Float]) -> Int {
        guard !unit.isEmpty, !stored.isEmpty else {
            return 0
        }
        let count = stored.count / unit.count
        vDSP_vflt8(stored, 1, &rows, 1, vDSP_Length(count * unit.count))
        vDSP_mmul(rows, 1, unit, 1, &scores, 1, vDSP_Length(count), 1, vDSP_Length(unit.count))
        return count
    }
}
