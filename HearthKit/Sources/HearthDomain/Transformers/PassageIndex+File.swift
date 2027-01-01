import Foundation
import HearthCore

// The index of passages as it is kept in a file, beside the chats' index and in the same manner.
//
//     "HPI2"                              4 bytes, what the file is and the version of this layout
//     vector length                       UInt32
//     model name                          UInt32 count, then that many bytes of UTF-8
//     server                              UInt64: what the chat server's address comes to, never the address
//     file count                          UInt32
//     for each reference file:
//         document identifier             16 bytes
//         fingerprint of its text         UInt64
//         passage count                   UInt32, how many passages the text is cut into
//         read count                      UInt32, how many of them, from the first, have a vector
//         vectors                         read count × vector length signed bytes
//
// Every number is little-endian. A file that is cut short, or is not one of these, is read as no index at all.
// So is a file of the first version, "HPI1", the layout before the server was kept: which server made it cannot
// be told, and the files are read again.
extension PassageIndex {
    /// What a file of this layout begins with.
    private static let magic = Data("HPI2".utf8)

    /// The index as the bytes of its file.
    var fileData: Data {
        var data = Self.magic
        data.append(number: UInt32(dimension))
        let name = Data(model.utf8)
        data.append(number: UInt32(name.count))
        data.append(name)
        data.append(number: server)
        data.append(number: UInt32(files.count))
        for (id, file) in files {
            data.append(identifier: id.rawValue)
            data.append(number: file.fingerprint)
            data.append(number: UInt32(file.passageCount))
            data.append(number: UInt32(dimension > 0 ? file.vectors.count / dimension : 0))
            file.vectors.withUnsafeBytes { data.append(contentsOf: $0) }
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
              let fileCount = reader.number(UInt32.self) else {
            return nil
        }
        var files: [AttachedDocument.ID: File] = [:]
        for _ in 0..<fileCount {
            guard let id = reader.identifier(),
                  let fingerprint = reader.number(UInt64.self),
                  let passageCount = reader.number(UInt32.self).map(Int.init),
                  let readCount = reader.number(UInt32.self).map(Int.init), readCount <= passageCount,
                  let vectors = reader.bytes(readCount, times: dimension) else {
                return nil
            }
            files[AttachedDocument.ID(id)] = File(fingerprint: fingerprint, passageCount: passageCount, vectors: vectors.map { Int8(bitPattern: $0) })
        }
        guard reader.isAtEnd else {
            return nil
        }
        self.init(model: String(decoding: name, as: UTF8.self), server: server, dimension: dimension, files: files)
    }
}
