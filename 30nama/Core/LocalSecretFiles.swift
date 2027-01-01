#if os(macOS)
import Darwin
import Foundation

/// For locally signed builds. Owner-only files are not encrypted against other apps of this user.
struct LocalSecretFiles {
    let directory: URL
    private let limit = 64 * 1024

    private func valid(_ name: String) -> Bool {
        switch name {
        case "session-token", "tmdb-key", "gemini-key", "subsource-key": return true
        default:
            return name.hasPrefix("download.") && UUID(uuidString: String(name.dropFirst(9))) != nil
                && name.utf8.count == 45
        }
    }

    // Pin the private directory for the whole operation and never follow a replacement symlink.
    private func openDirectory(create: Bool) -> Int32? {
        let path = directory.path
        if create && mkdir(path, 0o700) != 0 && errno != EEXIST { return nil }
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o777 == 0o700 else {
            close(fd)
            return nil
        }
        return fd
    }

    func read(_ account: String) -> String? {
        guard valid(account), let dir = openDirectory(create: false) else { return nil }
        defer { close(dir) }
        let fd = openat(dir, account, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_nlink == 1,
              info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o777 == 0o600,
              info.st_size > 0, info.st_size <= limit,
              let data = try? file.read(upToCount: limit + 1), data.count == info.st_size else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func write(_ text: String?, account: String) -> Bool {
        guard valid(account) else { return false }
        let data = Data((text ?? "").utf8)
        guard data.count <= limit else { return false }
        guard let dir = openDirectory(create: !data.isEmpty) else {
            var info = stat()
            return data.isEmpty && lstat(directory.path, &info) != 0 && errno == ENOENT
        }
        defer { close(dir) }
        if data.isEmpty { return unlinkat(dir, account, 0) == 0 || errno == ENOENT }

        // The temporary file is private from creation. A failed write leaves the old value intact.
        let name = "." + UUID().uuidString
        let fd = openat(dir, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return false }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            try file.write(contentsOf: data)
            try file.close()
            if renameat(dir, name, dir, account) == 0 { return true }
        } catch {
            try? file.close()
        }
        unlinkat(dir, name, 0)
        return false
    }
}
#endif
