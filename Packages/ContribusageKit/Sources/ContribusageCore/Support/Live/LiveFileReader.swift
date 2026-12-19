import Foundation

/// Reads the disk directly.
public struct LiveFileReader: FileReading {
    public init() {}

    public func enumerator(at folder: URL) -> FileManager.DirectoryEnumerator? {
        FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
    }

    public func handle(forReadingFrom file: URL, followingSymlinks: Bool) throws -> FileHandle {
        if followingSymlinks { return try FileHandle(forReadingFrom: file) }
        // Darwin aliases these system directories even for a symlink-free temporary tree.
        let path = file.path(percentEncoded: false)
        let absolute = path.hasPrefix("/var/") || path.hasPrefix("/tmp/") ? "/private" + path : path
        let fd = open(absolute, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard fd >= 0 else {
            if errno == ENOENT { throw CocoaError(.fileNoSuchFile) }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    public func contents(of file: URL) throws -> Data { try Data(contentsOf: file) }
}
