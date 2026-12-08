import AVFoundation
import Foundation
import MediaPlayer

/// Плеер: играет файл из базы замен (файл скачивается целиком и играет локально,
/// как это делает веб-версия с blob-ссылкой).
@MainActor
final class PlayerService: NSObject, ObservableObject {
    @Published private(set) var current: Song?
    @Published private(set) var isPlaying = false
    @Published private(set) var isLoading = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var errorText: String?

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var failedObserver: NSObjectProtocol?
    private var loadTask: Task<Void, Never>?
    private var didSetUp = false

    /// Очередь: треки, которые пойдут следующими.
    var queue: [Song] = []
    private var queueIndex = 0

    override init() {
        super.init()
        observe()
    }

    private func observe() {
        guard !didSetUp else { return }
        didSetUp = true

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self, let item = self.player.currentItem else { return }
            let total = item.duration.seconds
            guard total.isFinite, total > 0 else { return }
            self.progress = min(1, time.seconds / total)
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.playNext() }
        }

        failedObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let error = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
            Task { @MainActor in
                self?.errorText = error.map { "Не удалось воспроизвести: \($0)" } ?? "Не удалось воспроизвести трек"
                self?.isPlaying = false
            }
        }

        configureSession()
        configureRemoteCommands()
    }

    /// Кнопки на экране блокировки, в Пункте управления и на наушниках.
    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.removeTarget(nil)
        center.pauseCommand.removeTarget(nil)
        center.togglePlayPauseCommand.removeTarget(nil)
        center.nextTrackCommand.removeTarget(nil)
        center.previousTrackCommand.removeTarget(nil)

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

    private func resume() {
        guard current != nil else { return }
        player.play()
        isPlaying = true
        updatePlaybackState()
    }

    private func configureSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch {
            errorText = "Не удалось настроить аудио: \(error.localizedDescription)"
        }
    }

    // MARK: - Управление

    /// Ставит трек на воспроизведение и подгружает звук из базы замен.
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

        loadTask = Task { [weak self] in
            do {
                let (fileURL, _) = try await URLSession.shared.download(from: url)
                guard !Task.isCancelled else { return }
                let local = Self.stagingURL
                try? FileManager.default.removeItem(at: local)
                try FileManager.default.moveItem(at: fileURL, to: local)
                await self?.start(local: local, song: song)
            } catch {
                guard !Task.isCancelled else { return }
                self?.isLoading = false
                self?.errorText = "Не удалось скачать звук: \(error.localizedDescription)"
            }
        }
    }

    private func start(local: URL, song: Song) async {
        let item = AVPlayerItem(url: local)
        player.replaceCurrentItem(with: item)
        isLoading = false
        player.play()
        isPlaying = true
        updateNowPlaying(song)
    }

    func toggle() {
        guard current != nil else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
        updatePlaybackState()
    }

    func pause() {
        player.pause()
        isPlaying = false
        updatePlaybackState()
    }

    func playNext() {
        guard !queue.isEmpty else {
            player.pause()
            isPlaying = false
            return
        }
        guard queueIndex + 1 < queue.count else {
            player.seek(to: .zero)
            player.pause()
            isPlaying = false
            progress = 0
            return
        }
        queueIndex += 1
        play(queue[queueIndex], queue: queue)
    }

    func playPrevious() {
        guard !queue.isEmpty else { return }
        guard queueIndex > 0 else {
            player.seek(to: .zero)
            progress = 0
            return
        }
        queueIndex -= 1
        play(queue[queueIndex], queue: queue)
    }

    func seek(to fraction: Double) {
        guard let item = player.currentItem else { return }
        let total = item.duration.seconds
        guard total.isFinite, total > 0 else { return }
        player.seek(to: CMTime(seconds: total * fraction, preferredTimescale: 600))
        progress = fraction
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
        if song.duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = song.duration }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPRemoteCommandCenter.shared().playCommand.isEnabled = true
        MPRemoteCommandCenter.shared().pauseCommand.isEnabled = true
        MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled = hasNext
        MPRemoteCommandCenter.shared().previousTrackCommand.isEnabled = hasPrevious
    }

    private func updatePlaybackState() {
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private static var stagingURL: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("fck-current-audio")
    }
}
