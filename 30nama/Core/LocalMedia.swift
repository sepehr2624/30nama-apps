import Foundation

/// Local files are independent of catalogue metadata and network availability.
enum LocalMedia {
    static let cacheDirectory: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        #if os(macOS)
        let root = base.appendingPathComponent("CinemaMac-Media", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
        #else
        return base
        #endif
    }()

    static func canLookUp(id: Int, local: Bool) -> Bool { id > 0 && !local }

    static func resume(seconds: Double, duration: Double) -> Double? {
        guard seconds.isFinite, seconds > 5, duration <= 0 || seconds < duration * 0.97 else { return nil }
        return seconds
    }

    static func destination(chosen: String?, fallback: URL) -> URL {
        guard let chosen, !chosen.isEmpty else { return fallback }
        return URL(fileURLWithPath: chosen, isDirectory: true)
    }

    static func available(_ folder: URL) -> Bool {
        var directory: ObjCBool = false
        return FileManager.default.fileExists(atPath: folder.path, isDirectory: &directory)
            && directory.boolValue && FileManager.default.isWritableFile(atPath: folder.path)
    }

    static func fileName(_ name: String) -> String? {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"),
              !name.contains("\\"), !name.contains("\0") else { return nil }
        return name
    }

    /// Never overwrite an existing subtitle, including one created by a concurrent download.
    static func writeSubtitle(_ bytes: Data, to preferred: URL) -> URL? {
        guard !bytes.isEmpty, bytes.count <= SubtitleInput.limit else { return nil }
        let stem = preferred.deletingPathExtension()
        for index in 1...1000 {
            let url = index == 1 ? preferred : stem.deletingLastPathComponent()
                .appendingPathComponent("\(stem.lastPathComponent) (\(index)).\(preferred.pathExtension)")
            do {
                try bytes.write(to: url, options: .withoutOverwriting)
                return url
            } catch CocoaError.fileWriteFileExists { continue }
            catch { return nil }
        }
        return nil
    }

    static func finish(_ partial: URL, name: String, folder: URL) throws -> URL {
        guard let name = fileName(name), available(folder) else { throw CocoaError(.fileWriteNoPermission) }
        let wanted = folder.appendingPathComponent(name)
        let ext = wanted.pathExtension
        let stem = wanted.deletingPathExtension().lastPathComponent
        for index in 1...1000 {
            let target = index == 1 ? wanted : folder.appendingPathComponent("\(stem) (\(index))" + (ext.isEmpty ? "" : "." + ext))
            do {
                try FileManager.default.moveItem(at: partial, to: target)
                return target
            } catch CocoaError.fileWriteFileExists { continue }
        }
        throw CocoaError(.fileWriteFileExists)
    }
}

enum SubtitleInput {
    static let limit = 8 * 1024 * 1024

    static func local(_ url: URL) -> Data? {
        guard url.isFileURL, (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
              let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let bytes = try? file.read(upToCount: limit + 1), bytes.count <= limit else { return nil }
        return bytes
    }

    /// Bound the actual stream even when its content length is absent or inaccurate.
    static func fetch(_ request: URLRequest) async -> Data? {
        guard let scheme = request.url?.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let (bytes, response) = try? await URLSession.shared.bytes(for: request) else { return nil }
        defer { bytes.task.cancel() }
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              response.expectedContentLength <= limit else { return nil }
        var data = Data()
        do {
            for try await byte in bytes {
                guard data.count < limit, !Task.isCancelled else { return nil }
                data.append(byte)
            }
        } catch { return nil }
        return data.isEmpty ? nil : data
    }
}
