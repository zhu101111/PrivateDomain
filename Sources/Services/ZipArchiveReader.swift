import Foundation
import Compression

enum ZipArchiveError: LocalizedError {
    case invalidArchive
    case unsupportedCompression(UInt16)
    case decompressionFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidArchive:
            return "压缩包结构无效或已损坏（无法定位 ZIP 目录）。"
        case .unsupportedCompression(let method):
            return "不支持的 ZIP 压缩方式（Method \(method)）。"
        case .decompressionFailed(let name):
            return "解压文件失败：\(name)"
        }
    }
}

struct ZipEntry: Sendable {
    let path: String
    let data: Data
}

enum ZipArchiveCodec {
    private static let eocdSignature: UInt32 = 0x06054b50
    private static let centralDirSignature: UInt32 = 0x02014b50
    private static let localHeaderSignature: UInt32 = 0x04034b50

    /// Extracts all files from a standard ZIP / CHARX archive (supports Stored method 0 and Deflate method 8).
    static func extractEntries(from archiveData: Data) throws -> [ZipEntry] {
        guard archiveData.count >= 22 else {
            throw ZipArchiveError.invalidArchive
        }

        // Locate End of Central Directory (EOCD) scanning backwards up to 64KB + 22 bytes.
        let minOffset = max(0, archiveData.count - 65557)
        var eocdOffset: Int?
        var cursor = archiveData.count - 22
        while cursor >= minOffset {
            if readUInt32LE(archiveData, at: cursor) == eocdSignature {
                let commentLength = Int(readUInt16LE(archiveData, at: cursor + 20))
                if cursor + 22 + commentLength == archiveData.count {
                    eocdOffset = cursor
                    break
                }
            }
            cursor -= 1
        }

        guard let eocd = eocdOffset else {
            throw ZipArchiveError.invalidArchive
        }

        let entryCount = Int(readUInt16LE(archiveData, at: eocd + 10))
        let centralDirOffset = Int(readUInt32LE(archiveData, at: eocd + 16))
        guard centralDirOffset >= 0, centralDirOffset <= archiveData.count else {
            throw ZipArchiveError.invalidArchive
        }

        var entries: [ZipEntry] = []
        var cdPos = centralDirOffset

        for _ in 0..<entryCount {
            guard cdPos + 46 <= archiveData.count,
                  readUInt32LE(archiveData, at: cdPos) == centralDirSignature else {
                break
            }

            let compressionMethod = readUInt16LE(archiveData, at: cdPos + 10)
            let compressedSize = Int(readUInt32LE(archiveData, at: cdPos + 20))
            let uncompressedSize = Int(readUInt32LE(archiveData, at: cdPos + 24))
            let fileNameLen = Int(readUInt16LE(archiveData, at: cdPos + 28))
            let extraLen = Int(readUInt16LE(archiveData, at: cdPos + 30))
            let commentLen = Int(readUInt16LE(archiveData, at: cdPos + 32))
            let localHeaderOffset = Int(readUInt32LE(archiveData, at: cdPos + 42))

            let nameStart = cdPos + 46
            let nameEnd = nameStart + fileNameLen
            guard nameEnd <= archiveData.count else { break }
            let path = String(data: archiveData.subdata(in: nameStart..<nameEnd), encoding: .utf8) ?? ""

            cdPos = nameEnd + extraLen + commentLen

            // Skip directory placeholders
            if path.isEmpty || path.hasSuffix("/") {
                continue
            }

            guard localHeaderOffset + 30 <= archiveData.count,
                  readUInt32LE(archiveData, at: localHeaderOffset) == localHeaderSignature else {
                throw ZipArchiveError.invalidArchive
            }

            let localNameLen = Int(readUInt16LE(archiveData, at: localHeaderOffset + 26))
            let localExtraLen = Int(readUInt16LE(archiveData, at: localHeaderOffset + 28))
            let dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen
            let dataEnd = dataStart + compressedSize

            guard dataStart >= 0, dataEnd <= archiveData.count else {
                throw ZipArchiveError.invalidArchive
            }

            let compressedSlice = archiveData.subdata(in: dataStart..<dataEnd)

            let payload: Data
            switch compressionMethod {
            case 0:
                payload = compressedSlice
            case 8:
                payload = try inflateRawDeflate(compressedSlice, expectedSize: uncompressedSize, entryName: path)
            default:
                throw ZipArchiveError.unsupportedCompression(compressionMethod)
            }

            entries.append(ZipEntry(path: path, data: payload))
        }

        return entries
    }

    /// Creates a standard ZIP archive using Stored (method 0) entries, fully compatible with CHARX / ZIP tools.
    static func createArchive(entries: [ZipEntry]) -> Data {
        var archive = Data()
        var centralDirectory = Data()

        for entry in entries {
            let nameData = Data(entry.path.utf8)
            let crc = crc32(entry.data)
            let size = UInt32(entry.data.count)
            let localOffset = UInt32(archive.count)

            // Local file header
            appendUInt32LE(&archive, localHeaderSignature)
            appendUInt16LE(&archive, 20) // version needed
            appendUInt16LE(&archive, 0x0800) // UTF-8 filename flag
            appendUInt16LE(&archive, 0) // method: store
            appendUInt16LE(&archive, 0) // mod time
            appendUInt16LE(&archive, 0) // mod date
            appendUInt32LE(&archive, crc)
            appendUInt32LE(&archive, size)
            appendUInt32LE(&archive, size)
            appendUInt16LE(&archive, UInt16(nameData.count))
            appendUInt16LE(&archive, 0) // extra length
            archive.append(nameData)
            archive.append(entry.data)

            // Central directory entry
            appendUInt32LE(&centralDirectory, centralDirSignature)
            appendUInt16LE(&centralDirectory, 20) // version made by
            appendUInt16LE(&centralDirectory, 20) // version needed
            appendUInt16LE(&centralDirectory, 0x0800) // UTF-8 flag
            appendUInt16LE(&centralDirectory, 0) // method: store
            appendUInt16LE(&centralDirectory, 0) // mod time
            appendUInt16LE(&centralDirectory, 0) // mod date
            appendUInt32LE(&centralDirectory, crc)
            appendUInt32LE(&centralDirectory, size)
            appendUInt32LE(&centralDirectory, size)
            appendUInt16LE(&centralDirectory, UInt16(nameData.count))
            appendUInt16LE(&centralDirectory, 0) // extra length
            appendUInt16LE(&centralDirectory, 0) // comment length
            appendUInt16LE(&centralDirectory, 0) // disk start
            appendUInt16LE(&centralDirectory, 0) // internal attrs
            appendUInt32LE(&centralDirectory, 0) // external attrs
            appendUInt32LE(&centralDirectory, localOffset)
            centralDirectory.append(nameData)
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDirectory.count)
        archive.append(centralDirectory)

        // End of central directory record
        appendUInt32LE(&archive, eocdSignature)
        appendUInt16LE(&archive, 0)
        appendUInt16LE(&archive, 0)
        appendUInt16LE(&archive, UInt16(entries.count))
        appendUInt16LE(&archive, UInt16(entries.count))
        appendUInt32LE(&archive, cdSize)
        appendUInt32LE(&archive, cdOffset)
        appendUInt16LE(&archive, 0)

        return archive
    }

    /// Inflates raw deflate stream (RFC 1951) using Apple Compression (`COMPRESSION_ZLIB` handles raw deflate).
    static func inflateRawDeflate(_ compressed: Data, expectedSize: Int, entryName: String) throws -> Data {
        if compressed.isEmpty && expectedSize == 0 {
            return Data()
        }

        let chunkSize = max(65536, min(max(expectedSize, 4096), 4 * 1024 * 1024))
        var destination = Data()
        var scratch = [UInt8](repeating: 0, count: chunkSize)

        let dummySrc = UnsafePointer<UInt8>(bitPattern: 1)!
        let dummyDst = UnsafeMutablePointer<UInt8>(bitPattern: 1)!
        var stream = compression_stream(
            dst_ptr: dummyDst,
            dst_size: 0,
            src_ptr: dummySrc,
            src_size: 0,
            state: nil
        )

        let initStatus = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
        guard initStatus != COMPRESSION_STATUS_ERROR else {
            throw ZipArchiveError.decompressionFailed(entryName)
        }
        defer { compression_stream_destroy(&stream) }

        var finished = false
        try compressed.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.bindMemory(to: UInt8.self).baseAddress else {
                throw ZipArchiveError.decompressionFailed(entryName)
            }
            stream.src_ptr = base
            stream.src_size = compressed.count

            while !finished {
                let status: compression_status = scratch.withUnsafeMutableBytes { outBuf in
                    guard let outBase = outBuf.bindMemory(to: UInt8.self).baseAddress else {
                        return COMPRESSION_STATUS_ERROR
                    }
                    stream.dst_ptr = outBase
                    stream.dst_size = chunkSize
                    let s = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                    let written = chunkSize - stream.dst_size
                    if written > 0 {
                        destination.append(outBase, count: written)
                    }
                    return s
                }

                switch status {
                case COMPRESSION_STATUS_OK:
                    if stream.src_size == 0 && stream.dst_size == chunkSize {
                        finished = true
                    }
                case COMPRESSION_STATUS_END:
                    finished = true
                default:
                    throw ZipArchiveError.decompressionFailed(entryName)
                }
            }
        }

        return destination
    }

    static func inflateZlibStream(_ data: Data, entryName: String = "zTXt") throws -> Data {
        // RFC 1950 zlib stream wraps raw deflate with 2-byte header and 4-byte Adler-32 trailer.
        guard data.count > 6 else {
            throw ZipArchiveError.decompressionFailed(entryName)
        }
        let rawDeflate = data.subdata(in: 2..<(data.count - 4))
        return try inflateRawDeflate(rawDeflate, expectedSize: data.count * 4, entryName: entryName)
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                if (crc & 1) != 0 {
                    crc = (crc >> 1) ^ 0xEDB88320
                } else {
                    crc >>= 1
                }
            }
        }
        return crc ^ 0xFFFFFFFF
    }

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func appendUInt16LE(_ data: inout Data, _ value: UInt16) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    private static func appendUInt32LE(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }
}
