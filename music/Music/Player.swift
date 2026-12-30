import AVFoundation
import MediaPlayer
import Observation

/// Plays a list of songs, on through the lock screen.
@MainActor @Observable
final class Player {
    enum Repeats: CaseIterable { case off, all, one }

    private(set) var queue: [Song] = []
    private(set) var index = 0
    private(set) var playing = false
    private(set) var time = 0.0
    private(set) var duration = 0.0
    private(set) var shuffled = false
    var repeats = Repeats.off
    /// What could not be played, for the screen to say.
    var problem: String?

    var current: Song? { queue.indices.contains(index) ? queue[index] : nil }
    var fraction: Double { duration > 0 ? min(time / duration, 1) : 0 }

    @ObservationIgnored private let api: CloudAPI?
    @ObservationIgnored private let covers: CoverStore
    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var ordered: [Song] = []
    @ObservationIgnored private var opening: Task<Void, Never>?
    /// Whether the music should sound once the song is there. Pausing a song that is still on its way holds it back.
    @ObservationIgnored private var wanted = false
    /// The next song's link, asked for early so there is no wait between songs.
    @ObservationIgnored private var ahead: (id: Song.ID, asked: Date, url: Task<URL, Error>)?
    @ObservationIgnored private var watching: [Any] = []
    @ObservationIgnored private var status: NSKeyValueObservation?
    @ObservationIgnored private var seeking = false
    @ObservationIgnored private var failures = 0

    init(api: CloudAPI?, covers: CoverStore) {
        self.api = api
        self.covers = covers
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        watching.append(player.observe(\.timeControlStatus) { [weak self] player, _ in
            let on = player.timeControlStatus != .paused
            // Between two songs nothing sounds for a moment. That is not a pause.
            Task { @MainActor in if let self { self.playing = self.opening != nil ? self.wanted : on; self.publish() } }
        })
        watching.append(player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] now in
            MainActor.assumeIsolated { self?.tick(now.seconds) }
        })
        let centre = NotificationCenter.default
        watching.append(centre.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] note in
            let item = note.object as? AVPlayerItem
            MainActor.assumeIsolated { if let self, item === self.player.currentItem { self.finished() } }
        })
        watching.append(centre.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let ended = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.ended.rawValue
            let resumes = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0).contains(.shouldResume)
            MainActor.assumeIsolated { if ended, resumes { self?.resume() } }
        })
        command()
    }

    // MARK: Choosing

    func play(_ songs: [Song], at start: Int = 0) {
        guard songs.indices.contains(start) else { return }
        ordered = songs
        if shuffled { queue = [songs[start]] + songs.enumerated().filter { $0.offset != start }.map(\.element).shuffled(); index = 0 }
        else { queue = songs; index = start }
        failures = 0
        open()
    }

    /// From the first song to the last, whatever was shuffled before.
    func straight(_ songs: [Song]) {
        shuffled = false
        play(songs)
    }

    /// Puts a song after the one that is on, or at the end.
    func add(_ song: Song, next: Bool) {
        guard current != nil else { play([song]); return }
        queue.insert(song, at: next ? index + 1 : queue.count)
        ordered.insert(song, at: next ? (ordered.firstIndex { $0.id == current?.id } ?? ordered.count - 1) + 1 : ordered.count)
        prepareNext()
    }

    func shuffle(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        shuffled = true
        play(songs, at: .random(in: songs.indices))
    }

    func toggleShuffle() {
        shuffled.toggle()
        guard let current else { return }
        if shuffled { queue = [current] + ordered.filter { $0.id != current.id }.shuffled(); index = 0 }
        else { queue = ordered; index = ordered.firstIndex { $0.id == current.id } ?? 0 }
        prepareNext()
    }

    func jump(to index: Int) {
        guard queue.indices.contains(index) else { return }
        self.index = index
        failures = 0
        open()
    }

    func next() { step(1) }
    /// Back to the start of the song first, as every player does.
    func previous() { if time > 3 || (index == 0 && repeats != .all) { seek(to: 0) } else { step(-1) } }

    private func step(_ by: Int) {
        guard !queue.isEmpty else { return }
        let wanted = index + by
        if queue.indices.contains(wanted) { index = wanted }
        else if repeats == .all { index = (wanted + queue.count) % queue.count }
        else { pause(); seek(to: 0); return }
        open()
    }

    private func finished() {
        failures = 0
        if repeats == .one { seek(to: 0); player.play() } else { step(1) }
    }

    // MARK: Playing

    func toggle() { if playing { pause() } else { resume() } }
    func pause() {
        wanted = false
        player.pause()
        if opening != nil { playing = false }
    }
    func resume() {
        guard current != nil else { return }
        wanted = true
        activate()
        if opening != nil { playing = true; return }
        if player.currentItem == nil || player.currentItem?.status == .failed { open(at: time) } else { player.play() }
    }

    func seek(to seconds: Double) {
        let place = min(max(seconds, 0), duration > 0 ? duration : seconds)
        time = place
        seeking = true
        player.seek(to: CMTime(seconds: place, preferredTimescale: 600)) { [weak self] done in
            Task { @MainActor in if done { self?.seeking = false; self?.publish() } }
        }
    }

    func stop() {
        opening?.cancel()
        opening = nil
        wanted = false
        playing = false
        player.replaceCurrentItem(with: nil)
        queue = []; ordered = []; index = 0; time = 0; duration = 0; ahead = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Follows the library: new names and covers, and songs that are gone.
    func follow(_ songs: [Song]) {
        guard let playing = current else { return }
        let now = Dictionary(songs.map { ($0.id, $0) }) { first, _ in first }
        guard now[playing.id] != nil else { stop(); return }
        ordered = ordered.compactMap { now[$0.id] }
        queue = queue.compactMap { now[$0.id] }
        index = queue.firstIndex { $0.id == playing.id } ?? 0
        publish()
    }

    private func activate() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func open(at start: Double = 0) {
        guard let song = current, let api else { return }
        opening?.cancel()
        wanted = true
        playing = true
        player.pause()
        player.replaceCurrentItem(with: nil)
        time = start
        duration = song.seconds ?? 0
        activate()
        publish()
        opening = Task {
            do {
                let url: URL
                if let ahead, ahead.id == song.id, ahead.asked > .now.addingTimeInterval(-3600), start == 0 { url = try await ahead.url.value } else { url = try await api.link(song) }
                try Task.checkCancellation()
                let item = AVPlayerItem(url: url)
                item.audioTimePitchAlgorithm = .timeDomain
                status = item.observe(\.status) { [weak self] item, _ in
                    let state = item.status
                    Task { @MainActor in self?.changed(item, to: state) }
                }
                player.replaceCurrentItem(with: item)
                if start > 0 { await player.seek(to: CMTime(seconds: start, preferredTimescale: 600)) }
                try Task.checkCancellation()
                opening = nil
                if wanted { player.play() }
                prepareNext()
            } catch { if !Task.isCancelled { opening = nil; failed(song, error) } }
        }
    }

    private func changed(_ item: AVPlayerItem, to state: AVPlayerItem.Status) {
        guard item === player.currentItem, let song = current else { return }
        if state == .readyToPlay {
            failures = 0
            if item.duration.seconds.isFinite { duration = item.duration.seconds }
            publish()
        } else if state == .failed { failed(song, item.error) }
    }

    /// A link lasts half a day, so one that stopped working is asked for again before giving up.
    private func failed(_ song: Song, _ error: Error?) {
        failures += 1
        ahead = nil
        if failures == 1 { open(at: time); return }
        player.replaceCurrentItem(with: nil)
        playing = false
        problem = error is URLError ? "Check your internet connection, then try again." : "“\(song.title)” can't be played."
    }

    private func prepareNext() {
        let next = index + 1 < queue.count ? index + 1 : 0
        guard let api, queue.count > 1, ahead?.id != queue[next].id else { return }
        let song = queue[next]
        ahead = (song.id, .now, Task { try await api.link(song) })
    }

    private func tick(_ now: Double) { if !seeking, now.isFinite, player.currentItem != nil { time = now } }

    // MARK: The lock screen

    private func publish() {
        guard let song = current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title, MPMediaItemPropertyArtist: song.artist, MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: time, MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
        ]
        if let album = song.song?.album { info[MPMediaItemPropertyAlbumTitle] = album }
        let centre = MPNowPlayingInfoCenter.default()
        if let old = centre.nowPlayingInfo, old["song"] as? String == song.id, let picture = old[MPMediaItemPropertyArtwork] { info[MPMediaItemPropertyArtwork] = picture }
        info["song"] = song.id
        centre.nowPlayingInfo = info
        guard info[MPMediaItemPropertyArtwork] == nil, song.cover != nil else { return }
        Task {
            guard let image = await covers.image(for: song), current?.id == song.id else { return }
            centre.nowPlayingInfo?[MPMediaItemPropertyArtwork] = Self.artwork(image)
        }
    }

    /// Asked for on a thread of the system's own, so it must not belong to the main one.
    nonisolated private static func artwork(_ image: UIImage) -> MPMediaItemArtwork { MPMediaItemArtwork(boundsSize: image.size) { _ in image } }

    private func command() {
        let centre = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ act: @escaping @MainActor () -> Void) {
            command.addTarget { _ in Task { @MainActor in act() }; return .success }
        }
        on(centre.playCommand) { [weak self] in self?.resume() }
        on(centre.pauseCommand) { [weak self] in self?.pause() }
        on(centre.togglePlayPauseCommand) { [weak self] in self?.toggle() }
        on(centre.nextTrackCommand) { [weak self] in self?.next() }
        on(centre.previousTrackCommand) { [weak self] in self?.previous() }
        centre.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let place = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in self?.seek(to: place) }
            return .success
        }
    }
}
