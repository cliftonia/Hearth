import Foundation
import HearthCore

// The index of meanings as it is kept in a file: bytes, not text, since it is almost all numbers.
//
//     "HMI3"                              4 bytes, what the file is and the version of this layout
//     vector length                       UInt32
//     model name                          UInt32 count, then that many bytes of UTF-8
//     server                              UInt64: what the chat server's address comes to, never the address
//     chat count                          UInt32
//     for each chat:
//         chat identifier                 16 bytes
//         stamp                           the bits of a Double: seconds since the reference date
//         message count                   UInt32
//         for each message:               its identifier, 16 bytes, and its fingerprint, UInt64
//         vectors                         message count × vector length signed bytes
//
// Every number is little-endian. A file that is cut short, or is not one of these, is read as no index at all.
// So is a file of the first version, "HMI1", whose vectors were made before a model's task prefix
// (`EmbeddingModelRule.prefixes`) was put before each text, and one of the second, "HMI2", the layout before the
// server was kept: which server made such a file cannot be told, and its vectors are made again.
extension MeaningIndex {
    /// What a file of this layout begins with.
    private static let magic = Data("HMI3".utf8)

    /// The index as the bytes of its file.
    var fileData: Data {
        var data = Self.magic
        data.append(number: UInt32(dimension))
        let name = Data(model.utf8)
        data.append(number: UInt32(name.count))
        data.append(name)
        data.append(number: server)
        data.append(number: UInt32(chats.count))
        for (id, chat) in chats {
            data.append(identifier: id.rawValue)
            data.append(number: chat.modifiedAt.timeIntervalSinceReferenceDate.bitPattern)
            data.append(number: UInt32(chat.messageIDs.count))
            for (messageID, fingerprint) in zip(chat.messageIDs, chat.fingerprints) {
                data.append(identifier: messageID.rawValue)
                data.append(number: fingerprint)
            }
            chat.vectors.withUnsafeBytes { data.append(contentsOf: $0) }
        }
        return data
    }

    /// Reads the bytes of a file; `nil` for anything but a whole index of this layout.
    init?(fileData: Data) {
        var reader = MeaningFileReader(data: fileData)
        guard reader.bytes(Self.magic.count) == Self.magic,
              let dimension = reader.number(UInt32.self).map(Int.init),
              let nameCount = reader.number(UInt32.self),
              let name = reader.bytes(Int(nameCount)),
              let server = reader.number(UInt64.self),
              let chatCount = reader.number(UInt32.self) else {
            return nil
        }
        var chats: [Conversation.ID: Chat] = [:]
        for _ in 0..<chatCount {
            guard let id = reader.identifier(), let chat = reader.chat(vectorLength: dimension) else {
                return nil
            }
            chats[Conversation.ID(id)] = chat
        }
        guard reader.isAtEnd else {
            return nil
        }
        self.init(model: String(decoding: name, as: UTF8.self), server: server, dimension: dimension, chats: chats)
    }
}

/// Reads a file of an index from its beginning, giving `nil` once it asks for more than is there. The files of the
/// chats' index and of the passages' (`PassageIndex+File`) are read with it.
struct MeaningFileReader {
    private let data: Data
    private var place: Data.Index

    init(data: Data) {
        self.data = data
        place = data.startIndex
    }

    var isAtEnd: Bool {
        place == data.endIndex
    }

    /// The next bytes, as many as one count times another: the vectors of so many messages or passages. A file
    /// that is not an index may say counts too large to multiply, and is given `nil` like one cut short.
    mutating func bytes(_ count: Int, times length: Int) -> Data? {
        let (size, isOverflowing) = count.multipliedReportingOverflow(by: length)
        return isOverflowing ? nil : bytes(size)
    }

    /// The next bytes, as many as asked for.
    mutating func bytes(_ count: Int) -> Data? {
        guard count >= 0, data.endIndex - place >= count else {
            return nil
        }
        defer { place += count }
        return data[place..<place + count]
    }

    /// The next number, written little-endian.
    mutating func number<Number: FixedWidthInteger>(_ type: Number.Type) -> Number? {
        bytes(MemoryLayout<Number>.size).map { bytes in
            Number(littleEndian: bytes.withUnsafeBytes { $0.loadUnaligned(as: Number.self) })
        }
    }

    mutating func identifier() -> UUID? {
        bytes(MemoryLayout<uuid_t>.size).map { bytes in
            UUID(uuid: bytes.withUnsafeBytes { $0.loadUnaligned(as: uuid_t.self) })
        }
    }
}

private extension MeaningFileReader {
    /// What was read of one chat, after its identifier.
    mutating func chat(vectorLength: Int) -> MeaningIndex.Chat? {
        guard let stamp = number(UInt64.self), let count = number(UInt32.self).map(Int.init) else {
            return nil
        }
        var messageIDs: [Message.ID] = []
        var fingerprints: [UInt64] = []
        for _ in 0..<count {
            guard let id = identifier(), let fingerprint = number(UInt64.self) else {
                return nil
            }
            messageIDs.append(Message.ID(id))
            fingerprints.append(fingerprint)
        }
        guard let vectors = bytes(count, times: vectorLength) else {
            return nil
        }
        return MeaningIndex.Chat(
            modifiedAt: Date(timeIntervalSinceReferenceDate: Double(bitPattern: stamp)),
            messageIDs: messageIDs,
            fingerprints: fingerprints,
            vectors: vectors.map { Int8(bitPattern: $0) }
        )
    }
}

extension Data {
    /// Adds a number, little-endian.
    mutating func append<Number: FixedWidthInteger>(number: Number) {
        Swift.withUnsafeBytes(of: number.littleEndian) { append(contentsOf: $0) }
    }

    mutating func append(identifier: UUID) {
        Swift.withUnsafeBytes(of: identifier.uuid) { append(contentsOf: $0) }
    }
}
