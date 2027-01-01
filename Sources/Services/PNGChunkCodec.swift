import Foundation
import UIKit

enum PNGCodecError: LocalizedError {
    case invalidPNGHeader
    case missingCharacterChunk
    case invalidBase64Payload

    var errorDescription: String? {
        switch self {
        case .invalidPNGHeader:
            return "文件不是有效的 PNG 图片。"
        case .missingCharacterChunk:
            return "该 PNG 图片未包含角色卡文本块（chara / ccv3），请确认它未被聊天软件或图床压缩。"
        case .invalidBase64Payload:
            return "PNG 内的角色卡 Base64 数据损坏或无法解码。"
        }
    }
}

enum PNGChunkCodec {
    private static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    static func isPNG(_ data: Data) -> Bool {
        guard data.count >= 8 else { return false }
        return Array(data.prefix(8)) == pngSignature
    }

    // Detect even a damaged or unsupported payload before offering lossy conversion.
    static func hasCharacterKeyword(_ bytes: Data) -> Bool {
        guard isPNG(bytes) else { return false }
        var offset = 8
        while offset + 12 <= bytes.count {
            let length = Int(readUInt32BE(bytes, at: offset))
            let start = offset + 8
            guard start + length + 4 <= bytes.count else { break }
            let type = String(decoding: bytes[(start - 4)..<start], as: UTF8.self)
            if ["tEXt", "iTXt", "zTXt"].contains(type) {
                let key = bytes[start..<(start + min(6, length))].prefix(while: { $0 != 0 })
                if ["chara", "ccv3"].contains(String(decoding: key, as: UTF8.self).lowercased()) { return true }
            }
            offset = start + length + 4
        }
        return false
    }

    /// Extracts all text metadata chunks (tEXt / iTXt / zTXt) keyed by lowercase keyword.
    static func extractTextChunks(from pngData: Data) throws -> [String: String] {
        guard isPNG(pngData) else {
            throw PNGCodecError.invalidPNGHeader
        }

        var result: [String: String] = [:]
        var offset = 8

        while offset + 12 <= pngData.count {
            let length = Int(readUInt32BE(pngData, at: offset))
            let typeStart = offset + 4
            let typeEnd = offset + 8
            let dataStart = offset + 8
            let dataEnd = dataStart + length
            let nextOffset = dataEnd + 4

            guard dataEnd <= pngData.count, nextOffset <= pngData.count else { break }

            let chunkType = String(data: pngData.subdata(in: typeStart..<typeEnd), encoding: .ascii) ?? ""
            guard ["tEXt", "iTXt", "zTXt"].contains(chunkType) else {
                if chunkType == "IEND" { break }
                offset = nextOffset
                continue
            }
            let chunkData = pngData.subdata(in: dataStart..<dataEnd)

            if chunkType == "tEXt" {
                if let sep = chunkData.firstIndex(of: 0) {
                    let keyData = chunkData.subdata(in: chunkData.startIndex..<sep)
                    let valData = chunkData.subdata(in: chunkData.index(after: sep)..<chunkData.endIndex)
                    if let key = String(data: keyData, encoding: .isoLatin1)?.lowercased() {
                        let val = String(data: valData, encoding: .utf8) ?? String(data: valData, encoding: .isoLatin1) ?? ""
                        result[key] = val
                    }
                }
            } else if chunkType == "zTXt" {
                if let sep = chunkData.firstIndex(of: 0), sep + 2 < chunkData.endIndex {
                    let keyData = chunkData.subdata(in: chunkData.startIndex..<sep)
                    let compressedStart = chunkData.index(sep, offsetBy: 2)
                    let compressed = chunkData.subdata(in: compressedStart..<chunkData.endIndex)
                    if let key = String(data: keyData, encoding: .isoLatin1)?.lowercased(),
                       let inflated = try? ZipArchiveCodec.inflateZlibStream(compressed, entryName: key) {
                        let val = String(data: inflated, encoding: .utf8) ?? String(data: inflated, encoding: .isoLatin1) ?? ""
                        result[key] = val
                    }
                }
            } else if chunkType == "iTXt" {
                if let sep1 = chunkData.firstIndex(of: 0), sep1 + 3 < chunkData.endIndex {
                    let keyData = chunkData.subdata(in: chunkData.startIndex..<sep1)
                    let compFlag = chunkData[chunkData.index(after: sep1)]
                    var pos = chunkData.index(sep1, offsetBy: 3)
                    // Skip language tag (null-terminated) and translated keyword (null-terminated)
                    if let langEnd = chunkData[pos...].firstIndex(of: 0) {
                        pos = chunkData.index(after: langEnd)
                        if pos < chunkData.endIndex, let transEnd = chunkData[pos...].firstIndex(of: 0) {
                            pos = chunkData.index(after: transEnd)
                            let textBytes = chunkData.subdata(in: pos..<chunkData.endIndex)
                            let decodedBytes: Data
                            if compFlag == 1 {
                                decodedBytes = (try? ZipArchiveCodec.inflateZlibStream(textBytes, entryName: "iTXt")) ?? textBytes
                            } else {
                                decodedBytes = textBytes
                            }
                            if let key = String(data: keyData, encoding: .isoLatin1)?.lowercased(),
                               let val = String(data: decodedBytes, encoding: .utf8) {
                                result[key] = val
                            }
                        }
                    }
                }
            } else if chunkType == "IEND" {
                break
            }

            offset = nextOffset
        }

        return result
    }

    /// Extracts all valid character JSON payloads from a PNG (`ccv3` first, then `chara` fallback) so callers can merge metadata if one chunk omits extensions.
    static func extractAllCharacterJSONs(from pngData: Data) throws -> [(jsonData: Data, chunkKey: String)] {
        let chunks = try extractTextChunks(from: pngData)
        var results: [(jsonData: Data, chunkKey: String)] = []
        var sawInvalidBase64 = false

        let preferredKeys = ["ccv3", "chara"]
        for key in preferredKeys {
            if let rawValue = chunks[key], !rawValue.isEmpty {
                let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
                    if let directData = trimmed.data(using: .utf8) {
                        results.append((directData, key))
                        continue
                    }
                }
                let cleaned = trimmed.replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: "\r", with: "")
                if let decoded = Data(base64Encoded: cleaned, options: .ignoreUnknownCharacters) {
                    results.append((decoded, key))
                } else {
                    sawInvalidBase64 = true
                }
            }
        }

        if !results.isEmpty {
            return results
        }
        if sawInvalidBase64 {
            throw PNGCodecError.invalidBase64Payload
        }
        throw PNGCodecError.missingCharacterChunk
    }

    /// Extracts raw JSON Data from a character card PNG (`ccv3` preferred, falling back to `chara`).
    static func extractCharacterJSON(from pngData: Data) throws -> (jsonData: Data, chunkKey: String) {
        let all = try extractAllCharacterJSONs(from: pngData)
        return all[0]
    }

    /// Embeds `chara` and `ccv3` Base64 JSON chunks into a PNG image (stripping previous character chunks).
    static func embedCharacterJSON(into basePNGData: Data, v2JSONData: Data, v3JSONData: Data?) throws -> Data {
        guard isPNG(basePNGData) else {
            throw PNGCodecError.invalidPNGHeader
        }

        var output = Data(pngSignature)
        var offset = 8
        var inserted = false

        let charaChunk = makeTextChunk(keyword: "chara", value: v2JSONData.base64EncodedString())
        let ccv3Chunk = v3JSONData.map { makeTextChunk(keyword: "ccv3", value: $0.base64EncodedString()) }

        while offset + 12 <= basePNGData.count {
            let length = Int(readUInt32BE(basePNGData, at: offset))
            let typeStart = offset + 4
            let typeEnd = offset + 8
            let dataStart = offset + 8
            let dataEnd = dataStart + length
            let nextOffset = dataEnd + 4

            guard nextOffset <= basePNGData.count else { break }

            let chunkType = String(data: basePNGData.subdata(in: typeStart..<typeEnd), encoding: .ascii) ?? ""
            let fullChunk = basePNGData.subdata(in: offset..<nextOffset)

            // Skip existing chara / ccv3 text chunks so we never duplicate metadata
            if chunkType == "tEXt" || chunkType == "iTXt" || chunkType == "zTXt" {
                let chunkPayload = basePNGData.subdata(in: dataStart..<dataEnd)
                if let sep = chunkPayload.firstIndex(of: 0),
                   let key = String(data: chunkPayload.subdata(in: chunkPayload.startIndex..<sep), encoding: .isoLatin1)?.lowercased(),
                   (key == "chara" || key == "ccv3") {
                    offset = nextOffset
                    continue
                }
            }

            if chunkType == "IEND" {
                output.append(charaChunk)
                if let v3 = ccv3Chunk {
                    output.append(v3)
                }
                inserted = true
            }

            output.append(fullChunk)
            offset = nextOffset

            if chunkType == "IEND" {
                break
            }
        }

        if !inserted {
            output.append(charaChunk)
            if let v3 = ccv3Chunk {
                output.append(v3)
            }
            output.append(makeChunk(type: "IEND", payload: Data()))
        }

        return output
    }

    /// Generates a clean fallback PNG avatar if a character has no image yet.
    static func makePlaceholderAvatarPNG(title: String) -> Data {
        let size = CGSize(width: 512, height: 512)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { ctx in
            let colors = [
                UIColor(red: 0.16, green: 0.14, blue: 0.30, alpha: 1).cgColor,
                UIColor(red: 0.36, green: 0.24, blue: 0.56, alpha: 1).cgColor
            ]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1]) {
                ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }
            let letter = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 210, weight: .bold),
                .foregroundColor: UIColor(red: 0.96, green: 0.84, blue: 0.56, alpha: 1)
            ]
            let text = NSString(string: letter.isEmpty ? "域" : letter)
            let textSize = text.size(withAttributes: attrs)
            text.draw(
                at: CGPoint(x: (size.width - textSize.width) / 2, y: (size.height - textSize.height) / 2),
                withAttributes: attrs
            )
        }
        return image.pngData() ?? Data()
    }

    private static func makeTextChunk(keyword: String, value: String) -> Data {
        var payload = Data(keyword.utf8)
        payload.append(0)
        payload.append(Data(value.utf8))
        return makeChunk(type: "tEXt", payload: payload)
    }

    private static func makeChunk(type: String, payload: Data) -> Data {
        var chunk = Data()
        appendUInt32BE(&chunk, UInt32(payload.count))
        let typeBytes = Data(type.utf8.prefix(4))
        chunk.append(typeBytes)
        chunk.append(payload)
        var crcInput = Data()
        crcInput.append(typeBytes)
        crcInput.append(payload)
        appendUInt32BE(&chunk, ZipArchiveCodec.crc32(crcInput))
        return chunk
    }

    private static func readUInt32BE(_ data: Data, at offset: Int) -> UInt32 {
        (UInt32(data[offset]) << 24)
            | (UInt32(data[offset + 1]) << 16)
            | (UInt32(data[offset + 2]) << 8)
            | UInt32(data[offset + 3])
    }

    private static func appendUInt32BE(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8((value >> 24) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8(value & 0xFF))
    }
}
