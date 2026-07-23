//
//  GzipDecompressor.swift
//  Apple Operation System Manage
//

import Foundation
import zlib

enum GzipError: Error, LocalizedError {
    case emptyInput
    case initFailed
    case inflateFailed(Int32)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Empty gzip payload"
        case .initFailed:
            return "Failed to initialize gzip stream"
        case .inflateFailed(let code):
            return "Gzip inflate failed (zlib \(code))"
        }
    }
}

enum GzipDecompressor {
    /// Decompress gzip-wrapped data (AppleDB `main.json.gz`).
    nonisolated static func decompress(_ data: Data) throws -> Data {
        guard !data.isEmpty else { throw GzipError.emptyInput }

        return try data.withUnsafeBytes { (rawBuffer: UnsafeRawBufferPointer) -> Data in
            guard let baseAddress = rawBuffer.bindMemory(to: Bytef.self).baseAddress else {
                throw GzipError.initFailed
            }

            var stream = z_stream()
            stream.next_in = UnsafeMutablePointer(mutating: baseAddress)
            stream.avail_in = uInt(rawBuffer.count)

            // 15 window bits + 32 enables gzip decoding
            let initStatus = inflateInit2_(
                &stream,
                15 + 32,
                ZLIB_VERSION,
                Int32(MemoryLayout<z_stream>.size)
            )
            guard initStatus == Z_OK else { throw GzipError.initFailed }
            defer { inflateEnd(&stream) }

            let chunkSize = 512 * 1024
            var output = Data()
            var status: Int32 = Z_OK

            while status != Z_STREAM_END {
                var chunk = Data(count: chunkSize)
                let produced: Int = chunk.withUnsafeMutableBytes { outBuffer in
                    guard let outBase = outBuffer.bindMemory(to: Bytef.self).baseAddress else {
                        return 0
                    }
                    stream.next_out = outBase
                    stream.avail_out = uInt(chunkSize)
                    status = inflate(&stream, Z_NO_FLUSH)
                    return chunkSize - Int(stream.avail_out)
                }

                if status != Z_OK && status != Z_STREAM_END {
                    throw GzipError.inflateFailed(status)
                }
                if produced > 0 {
                    output.append(chunk.prefix(produced))
                }
                if produced == 0 && status == Z_OK {
                    // Avoid infinite loop on pathological streams
                    throw GzipError.inflateFailed(status)
                }
            }

            return output
        }
    }
}
