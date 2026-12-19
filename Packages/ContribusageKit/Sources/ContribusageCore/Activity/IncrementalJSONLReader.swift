import Darwin
import Foundation

/// Reads line files incrementally (SPEC §8.3.5, FR-26): per file its identity and offset, so each
/// read hands over only the complete lines appended since the last one. Decoding the lines is the provider's job.
public struct IncrementalJSONLReader: Sendable {
    /// What a read found, and so what to do with what the file contributed before.
    public enum Outcome: Equatable, Sendable {
        /// The file no longer exists; its state is dropped (frozen history is not the reader's concern).
        case gone
        /// Read from 0 because its identity changed or it shrank: drop what it contributed before.
        case rescanned
        /// Read on from the last offset: the lines add to what it contributed before.
        case appended
    }

    private struct State {
        /// Device and inode.
        var identity: (dev_t, ino_t)
        var offset: UInt64 = 0
        var oversized = false
    }

    private var files: [URL: State] = [:]
    private let fileReader: any FileReading

    private let followingSymlinks: Bool
    private let maximumLineBytes: Int

    public init(fileReader: any FileReading, maximumLineBytes: Int = .max, followingSymlinks: Bool = true) {
        self.fileReader = fileReader
        self.followingSymlinks = followingSymlinks
        self.maximumLineBytes = maximumLineBytes
    }

    /// Calls `body` with each complete line appended since the last read, in order, without its newline; empty lines
    /// are left out. The file is streamed through a fixed buffer and each line is released after `body` returns, so
    /// memory does not grow with the file (NFR-2).
    ///
    /// An oversize line is skipped through its newline. `onRescan` runs before any replacement lines.
    /// When it throws, discard the lines `body` received: the next read hands them over again.
    public mutating func read(_ url: URL, onRescan: () -> Void = {}, lines body: (Data) -> Void) throws -> Outcome {
        let handle: FileHandle
        do {
            handle = try fileReader.handle(forReadingFrom: url, followingSymlinks: followingSymlinks)
        } catch CocoaError.fileNoSuchFile {
            files[url] = nil
            return .gone
        }
        defer { try? handle.close() }

        // Identity and size from the open descriptor, so a replace between stat and read cannot mix two files.
        var info = stat()
        guard fstat(handle.fileDescriptor, &info) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        guard info.st_mode & S_IFMT == S_IFREG else { throw POSIXError(.EINVAL) }
        let identity = (info.st_dev, info.st_ino)
        let previous = files[url]
        let isRescan = previous.map { $0.identity != identity || UInt64(info.st_size) < $0.offset } ?? false
        var state = (isRescan ? nil : previous) ?? State(identity: identity)

        if isRescan { onRescan() }
        var pending = Data()
        func append(_ bytes: UnsafeRawBufferPointer) {
            if bytes.count > maximumLineBytes - pending.count { state.oversized = true }
            if !state.oversized { pending.append(contentsOf: bytes) }
        }
        try handle.seek(toOffset: state.offset)
        try withUnsafeTemporaryAllocation(byteCount: 1 << 16, alignment: 1) { buffer in
            while state.offset < UInt64(info.st_size) {
                try Task.checkCancellation()
                let count = Darwin.read(
                    handle.fileDescriptor, buffer.baseAddress, min(buffer.count, Int(info.st_size) - Int(state.offset)))
                guard count >= 0 else {
                    if errno == EINTR { continue }
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                if count == 0 { break }
                state.offset += UInt64(count)
                let bytes = UnsafeRawBufferPointer(rebasing: buffer[..<count])
                var start = 0
                while let newline = memchr(buffer.baseAddress! + start, 0x0A, count - start) {
                    let end = buffer.baseAddress!.distance(to: newline)
                    append(UnsafeRawBufferPointer(rebasing: bytes[start..<end]))
                    if !state.oversized && !pending.isEmpty { body(pending) }
                    state.oversized = false
                    pending = Data()
                    start = end + 1
                }
                append(UnsafeRawBufferPointer(rebasing: bytes[start...]))
            }
        }
        // Leave the incomplete line on disk so provider state never retains its raw bytes.
        if !state.oversized { state.offset -= UInt64(pending.count) }
        files[url] = state
        return isRescan ? .rescanned : .appended
    }
}
