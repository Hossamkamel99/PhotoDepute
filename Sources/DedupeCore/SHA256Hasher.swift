import Foundation
import CryptoKit

public enum SHA256Hasher {

    /// Streams the file in 1 MiB chunks, so even multi-gigabyte files use constant memory.
    public static func hash(fileAt url: URL, isCancelled: () -> Bool = { false }) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            let chunk: Data? = try autoreleasepool { try handle.read(upToCount: 1 << 20) }
            guard let data = chunk, !data.isEmpty else { break }
            hasher.update(data: data)
            if isCancelled() { throw CancellationError() }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
