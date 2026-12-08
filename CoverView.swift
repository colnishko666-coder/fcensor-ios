import SwiftUI

/// Асинхронно подгружает картинку с дисковым кэшем.
struct CoverView: View {
    let url: URL?
    var size: CGFloat = 52
    var corner: CGFloat = 8

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(Color.secondary.opacity(0.18))
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.38))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .task(id: url?.absoluteString) {
            guard let url else { return }
            image = await ImageCache.shared.image(for: url)
        }
    }
}

/// Простой дисковый кэш обложек.
actor ImageCache {
    static let shared = ImageCache()
    private var memory: [String: UIImage] = [:]

    func image(for url: URL) async -> UIImage? {
        let key = url.absoluteString
        if let hit = memory[key] { return hit }
        let file = Self.directory.appendingPathComponent(Self.name(for: key))
        if let data = try? Data(contentsOf: file), let cached = UIImage(data: data) {
            memory[key] = cached
            return cached
        }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            let (data, _) = try await URLSession.shared.data(for: request)
            guard let image = UIImage(data: data) else { return nil }
            memory[key] = image
            try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            return image
        } catch {
            return nil
        }
    }

    static var directory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("covers")
    }

    static func name(for key: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }
}
