import Foundation

/// Дисковый кэш аудио. Следующие треки скачиваются заранее, поэтому
/// переключение происходит мгновенно и кажется, что загрузки нет вовсе.
actor AudioCache {
    static let shared = AudioCache()

    /// Сколько файлов держим на диске, прежде чем удалять самые старые.
    private let maxFiles = 60
    private let extensions = ["mp3", "flac", "ogg", "m4a", "wav"]

    private let directory: URL
    private var inFlight: [String: Task<URL?, Never>] = [:]

    init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        directory = base.appendingPathComponent("audio", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    // MARK: - Чтение

    /// Уже скачанный файл, если он есть на диске.
    func cached(for url: URL) -> URL? {
        let key = Self.key(url)
        for ext in extensions {
            let candidate = directory.appendingPathComponent("\(key).\(ext)")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    /// Скачивает трек (или ждёт уже идущую загрузку) и отдаёт путь к файлу.
    func fetch(_ url: URL) async -> URL? {
        if let hit = cached(for: url) { return hit }

        let key = Self.key(url)
        if let running = inFlight[key] { return await running.value }

        let task = Task<URL?, Never> { [directory] in
            do {
                let (temp, response) = try await URLSession.shared.download(from: url)
                let expected = (response as? HTTPURLResponse)?.expectedContentLength ?? 0

                let ext = AudioFile.extensionFor(file: temp)
                let target = directory.appendingPathComponent("\(key).\(ext)")
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: temp, to: target)

                let attributes = try? FileManager.default.attributesOfItem(atPath: target.path)
                let bytes = (attributes?[.size] as? Int) ?? Int(expected)
                guard bytes > 1024 else {
                    try? FileManager.default.removeItem(at: target)
                    return nil
                }
                return target
            } catch {
                return nil
            }
        }

        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil
        if result != nil { trim() }
        return result
    }

    /// Качает треки в фоне, не мешая текущему воспроизведению.
    func prefetch(_ urls: [URL]) {
        for url in urls {
            let key = Self.key(url)
            guard cached(for: url) == nil, inFlight[key] == nil else { continue }
            Task { _ = await fetch(url) }
        }
    }

    // MARK: - Обслуживание

    /// Держит размер кэша под контролем: удаляет самые старые файлы.
    private func trim() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])) ?? []
        guard files.count > maxFiles else { return }

        let sorted = files.sorted {
            let left = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            let right = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            return left < right
        }
        for file in sorted.prefix(files.count - maxFiles) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Синхронная проверка кэша: нужна для мгновенного старта без await.
    nonisolated static func cachedFile(for url: URL) -> URL? {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("audio", isDirectory: true)
        let key = Self.key(url)
        for ext in ["mp3", "flac", "ogg", "m4a", "wav"] {
            let candidate = base.appendingPathComponent("\(key).\(ext)")
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    /// Стабильный ключ файла в кэше.
    static func key(_ url: URL) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in url.absoluteString.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }
}

/// Определение формата файла по его сигнатуре: плееру нужно правильное расширение.
enum AudioFile {
    static func extensionFor(file: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: file),
              let head = try? handle.read(upToCount: 12), head.count >= 4 else { return "mp3" }
        try? handle.close()
        let b = [UInt8](head)
        if b[0] == 0x49, b[1] == 0x44, b[2] == 0x33 { return "mp3" }          // ID3
        if b[0] == 0xFF, (b[1] & 0xE0) == 0xE0 { return "mp3" }                // MPEG
        if b[0] == 0x66, b[1] == 0x4C, b[2] == 0x61, b[3] == 0x43 { return "flac" }
        if b[0] == 0x4F, b[1] == 0x67, b[2] == 0x67, b[3] == 0x53 { return "ogg" }
        if b.count >= 8, b[4] == 0x66, b[5] == 0x74, b[6] == 0x79, b[7] == 0x70 { return "m4a" }
        if b[0] == 0x52, b[1] == 0x49, b[2] == 0x46, b[3] == 0x46 { return "wav" }
        return "mp3"
    }
}
