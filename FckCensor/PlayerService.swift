import AVFoundation
import Foundation
import MediaPlayer

/// Плеер. Файл без цензуры скачивается целиком и играет локально:
/// так работает и перемотка, и фоновое воспроизведение.
@MainActor
final class PlayerService: NSObject, ObservableObject {
    @Published private(set) var current: Song?
    @Published private(set) var isPlaying = false
    @Published private(set) var isLoading = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var errorText: String?
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var duration: Double = 0
    @Published var isShuffled = false
    @Published var repeatMode: RepeatMode = .off

    enum RepeatMode: Int {
        case off = 0
        case all = 1
        case one = 2

        var icon: String {
            switch self {
            case .off, .all: return "repeat"
            case .one: return "repeat.1"
            }
        }
    }

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var failObserver: NSObjectProtocol?
    private var loadTask: Task<Void, Never>?
    private var configured = false

    @Published private(set) var queue: [Song] = []
    @Published private(set) var queueIndex = 0
    private var shuffleBag: [Int] = []

    override init() {
        super.init()
        configure()
    }

    private func configure() {
        guard !configured else { return }
        configured = true

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self, let item = self.player.currentItem else { return }
            let total = item.duration.seconds
            self.elapsed = time.seconds
            if total.isFinite, total > 0 {
                self.duration = total
                self.progress = min(1, time.seconds / total)
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.playNext() }
        }

        failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime, object: nil, queue: .main
        ) { [weak self] note in
            let text = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
            Task { @MainActor in
                self?.errorText = text.map { "Не удалось воспроизвести: \($0)" } ?? "Не удалось воспроизвести"
                self?.isPlaying = false
            }
        }

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
        configureRemote()
    }

    private func configureRemote() {
        let center = MPRemoteCommandCenter.shared()
        for command in [center.playCommand, center.pauseCommand, center.togglePlayPauseCommand,
                        center.nextTrackCommand, center.previousTrackCommand] {
            command.removeTarget(nil)
            command.isEnabled = true
        }
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.toggle() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playNext() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playPrevious() }
            return .success
        }
    }

    // MARK: - Воспроизведение

    func play(_ song: Song, queue: [Song] = []) {
        guard let url = song.replacementURL else {
            errorText = "У этого трека нет версии без цензуры в базе"
            return
        }

        loadTask?.cancel()
        self.queue = queue
        if let index = queue.firstIndex(where: { $0.id == song.id }) { queueIndex = index }

        current = song
        errorText = nil
        isLoading = true
        progress = 0
        elapsed = 0
        duration = song.duration

        loadTask = Task { [weak self] in
            do {
                // Скачиваем файл, чтобы играть без буферизации и с перемоткой.
                let (tempURL, response) = try await URLSession.shared.download(from: url)
                guard !Task.isCancelled else { return }

                let size = (response as? HTTPURLResponse)?.expectedContentLength ?? 0
                let target = Self.stagingURL(Self.extensionFor(file: tempURL))
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: tempURL, to: target)

                let attributes = try? FileManager.default.attributesOfItem(atPath: target.path)
                let bytes = (attributes?[.size] as? Int) ?? Int(size)
                guard bytes > 1024 else {
                    self?.isLoading = false
                    self?.errorText = "Файл не скачался (пустой ответ)"
                    return
                }

                self?.start(file: target, song: song)
            } catch {
                guard !Task.isCancelled else { return }
                self?.isLoading = false
                self?.errorText = "Не удалось скачать звук: \(error.localizedDescription)"
            }
        }
    }

    private func start(file: URL, song: Song) {
        let item = AVPlayerItem(url: file)
        player.replaceCurrentItem(with: item)
        isLoading = false

        // Длительность подхватит наблюдатель времени, как только файл прогрузится.

        player.play()
        isPlaying = true
        updateNowPlaying(song)
    }

    /// Перемешивание: очередь перемешивается, текущий трек остаётся первым.
    func toggleShuffle() {
        isShuffled.toggle()
        shuffleBag = []
    }

    /// Повтор: выкл → вся очередь → один трек.
    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    func toggle() {
        guard current != nil else { return }
        if isPlaying { pause() } else { resume() }
    }

    func resume() {
        guard current != nil else { return }
        player.play()
        isPlaying = true
        updatePlaybackState()
    }

    func pause() {
        player.pause()
        isPlaying = false
        updatePlaybackState()
    }

    func playNext() {
        guard !queue.isEmpty else {
            pause()
            return
        }

        if repeatMode == .one {
            seek(to: 0)
            resume()
            return
        }

        if isShuffled, queue.count > 1 {
            queueIndex = nextShuffledIndex()
            play(queue[queueIndex], queue: queue)
            return
        }

        guard queueIndex + 1 < queue.count else {
            if repeatMode == .all {
                queueIndex = 0
                play(queue[0], queue: queue)
            } else {
                player.seek(to: .zero)
                pause()
                progress = 0
                elapsed = 0
            }
            return
        }
        queueIndex += 1
        play(queue[queueIndex], queue: queue)
    }

    func playPrevious() {
        guard !queue.isEmpty else { return }

        if isShuffled, queue.count > 1 {
            queueIndex = nextShuffledIndex()
            play(queue[queueIndex], queue: queue)
            return
        }

        guard queueIndex > 0 else {
            player.seek(to: .zero)
            progress = 0
            elapsed = 0
            return
        }
        queueIndex -= 1
        play(queue[queueIndex], queue: queue)
    }

    /// Следующий индекс при перемешивании: мешок без повторов, пока не кончится.
    private func nextShuffledIndex() -> Int {
        if shuffleBag.isEmpty {
            shuffleBag = Array(0..<queue.count).filter { $0 != queueIndex }.shuffled()
        }
        guard let next = shuffleBag.popLast() else { return queueIndex }
        return next
    }

    /// Что играет дальше — для блока «Далее» в плеере.
    var upNext: [Song] {
        guard !queue.isEmpty else { return [] }
        if isShuffled {
            return Array(queue.filter { $0.id != current?.id }.prefix(50))
        }
        guard queueIndex + 1 < queue.count else { return [] }
        return Array(queue[(queueIndex + 1)...].prefix(50))
    }

    func jump(to song: Song) {
        guard let index = queue.firstIndex(where: { $0.id == song.id }) else { return }
        queueIndex = index
        play(queue[index], queue: queue)
    }

    func seek(to fraction: Double) {
        guard duration > 0 else { return }
        player.seek(to: CMTime(seconds: duration * fraction, preferredTimescale: 600))
        progress = fraction
        elapsed = duration * fraction
    }

    var hasNext: Bool { !queue.isEmpty && queueIndex + 1 < queue.count }
    var hasPrevious: Bool { !queue.isEmpty && queueIndex > 0 }

    // MARK: - Экран блокировки

    private func updateNowPlaying(_ song: Song) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.displayTitle,
            MPMediaItemPropertyArtist: song.artistLine,
            MPNowPlayingInfoPropertyPlaybackRate: 1.0,
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func updatePlaybackState() {
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - Файл

    /// Расширение по сигнатуре: AVPlayer определяет формат по нему.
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

    static func stagingURL(_ ext: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("fck-audio.\(ext)")
    }
}
