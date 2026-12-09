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
    /// Огибающая громкости текущего трека — по ней пульсирует обложка.
    @Published private(set) var envelope: [Float] = []
    private(set) var pulseAnchor = Date()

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
            self.pulseAnchor = Date()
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

        // Мгновенный путь: файл уже в кэше — играем сразу, без ожидания.
        if let ready = AudioCache.cachedFile(for: url) {
            start(file: ready, song: song)
            prefetchAround()
            return
        }

        loadTask = Task { [weak self] in
            guard let file = await AudioCache.shared.fetch(url) else {
                guard !Task.isCancelled else { return }
                self?.isLoading = false
                self?.errorText = "Не удалось скачать звук"
                return
            }
            guard !Task.isCancelled else { return }
            self?.start(file: file, song: song)
            self?.prefetchAround()
        }
    }

    /// Качает следующие треки заранее: переключение становится мгновенным.
    private func prefetchAround() {
        var urls: [URL] = []
        if !queue.isEmpty {
            let from = min(queueIndex + 1, queue.count)
            if from < queue.count {
                for song in queue[from...].prefix(3) {
                    if let url = song.replacementURL { urls.append(url) }
                }
            }
        }
        if isShuffled {
            for song in queue.shuffled().prefix(3) {
                if let url = song.replacementURL, !urls.contains(url) { urls.append(url) }
            }
        }
        guard !urls.isEmpty else { return }
        Task { await AudioCache.shared.prefetch(urls) }
    }

    private func start(file: URL, song: Song) {
        let item = AVPlayerItem(url: file)
        player.replaceCurrentItem(with: item)
        isLoading = false

        // Длительность подхватит наблюдатель времени, как только файл прогрузится.

        player.play()
        isPlaying = true
        updateNowPlaying(song)
        loadEnvelope(for: file)
    }

    /// Разбирает громкость трека в фоне, чтобы обложка пульсировала в такт.
    private func loadEnvelope(for file: URL) {
        envelope = []
        Task { [weak self] in
            let values = await Task.detached(priority: .utility) {
                AudioEnvelope.build(for: file)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.envelope = values
        }
    }

    /// Уровень громкости в момент `date` — для плавной пульсации обложки.
    func level(at date: Date) -> Double {
        guard isPlaying else { return 0 }
        let seconds = elapsed + max(0, date.timeIntervalSince(pulseAnchor))
        return level(atSeconds: seconds)
    }

    /// Уровень по позиции в треке, с интерполяцией между окнами.
    func level(atSeconds seconds: Double) -> Double {
        guard !envelope.isEmpty, AudioEnvelope.step > 0 else { return 0 }
        let position = seconds / AudioEnvelope.step
        let index = Int(position)
        guard index >= 0, index < envelope.count else { return 0 }

        let current = Double(envelope[index])
        if index + 1 < envelope.count {
            let fraction = position - Double(index)
            let next = Double(envelope[index + 1])
            return current + (next - current) * fraction
        }
        return current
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

        // Обложка для экрана блокировки и системного плеера.
        loadArtwork(for: song)
    }

    private func loadArtwork(for song: Song) {
        guard let url = coverLink(song.cover, size: 600) else { return }
        let songID = song.id

        Task { [weak self] in
            let image = await ImageCache.shared.image(for: url)
            guard let self, let image, self.current?.id == songID else { return }
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
            info[MPMediaItemPropertyArtwork] = artwork
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }
    }

    private func updatePlaybackState() {
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
