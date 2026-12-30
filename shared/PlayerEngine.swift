import AVKit

/// One audio or subtitle track, whichever engine found it.
struct Track: Hashable, Identifiable {
    let id: Int
    let name: String
    /// A short tag such as "en" or "ta", the same for every engine, so a choice carries over between films.
    let language: String?
}

struct Film {
    var duration: Double
    var audio: [Track]
    var subtitles: [Track]
    var defaultAudio: Track?
}

enum PlayerEvent { case time(Double), duration(Double), playing(Bool), landed(Double), failed }

/// What plays a film. Apple's player is used wherever it can open the file, and mpv for the rest.
@MainActor
protocol PlayerEngine: AnyObject {
    var layer: CALayer { get }
    var report: ((PlayerEvent) -> Void)? { get set }
    var pip: AVPictureInPictureController? { get }
    /// Opens the film, paused. Nil means it cannot be played.
    func open(at start: Double?) async -> Film?
    func play()
    func pause()
    /// Reports `.landed` when the picture is there.
    func seek(to seconds: Double)
    func set(speed: Float)
    func set(volume: Double)
    func set(muted: Bool)
    func set(fills: Bool)
    func choose(audio: Track)
    func choose(subtitle: Track?)
    func stop()
}

@MainActor
final class AppleEngine: PlayerEngine {
    let player: AVPlayer
    private let surface: AVPlayerLayer
    var layer: CALayer { surface }
    var report: ((PlayerEvent) -> Void)?
    private(set) lazy var pip = AVPictureInPictureController.isPictureInPictureSupported() ? AVPictureInPictureController(playerLayer: surface) : nil

    private var audioGroup: AVMediaSelectionGroup?
    private var subtitleGroup: AVMediaSelectionGroup?
    private var observers: [NSKeyValueObservation] = []
    private var clock: Any?

    init(asset: AVURLAsset) {
        let item = AVPlayerItem(asset: asset)
        player = AVPlayer(playerItem: item)
        player.appliesMediaSelectionCriteriaAutomatically = false
        surface = AVPlayerLayer(player: player)
        surface.videoGravity = .resizeAspect
        observers = [
            item.observe(\.status) { [weak self] item, _ in let bad = item.status == .failed; Task { @MainActor in if bad { self?.report?(.failed) } } },
            player.observe(\.timeControlStatus) { [weak self] player, _ in
                let on = player.timeControlStatus != .paused
                Task { @MainActor in self?.report?(.playing(on)) }
            },
        ]
        clock = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 5), queue: .main) { [weak self] now in
            MainActor.assumeIsolated { self?.report?(.time(now.seconds)) }
        }
    }

    func open(at start: Double?) async -> Film? {
        guard let asset = player.currentItem?.asset,
              let length = try? await asset.load(.duration).seconds, length.isFinite else { return nil }
        audioGroup = try? await asset.loadMediaSelectionGroup(for: .audible)
        subtitleGroup = try? await asset.loadMediaSelectionGroup(for: .legible)
        let audio = tracks(audioGroup, audioGroup?.options ?? [])
        let subtitles = tracks(subtitleGroup, subtitleGroup.map { AVMediaSelectionGroup.mediaSelectionOptions(from: $0.options, withoutMediaCharacteristics: [.containsOnlyForcedSubtitles]) } ?? [])
        let first = audioGroup?.defaultOption.flatMap { audioGroup?.options.firstIndex(of: $0) }
        if let start { await player.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
        return Film(duration: length, audio: audio, subtitles: subtitles, defaultAudio: audio.first { $0.id == first } ?? audio.first)
    }

    private func tracks(_ group: AVMediaSelectionGroup?, _ options: [AVMediaSelectionOption]) -> [Track] {
        options.compactMap { option in
            group?.options.firstIndex(of: option).map { Track(id: $0, name: option.displayName, language: option.extendedLanguageTag) }
        }
    }

    func play() { player.play() }
    func pause() { player.pause() }
    func seek(to seconds: Double) {
        let slack = CMTime(seconds: 0.25, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: slack, toleranceAfter: slack) { [weak self] done in
            Task { @MainActor in if done { self?.report?(.landed(seconds)) } }
        }
    }
    func set(speed: Float) { player.defaultRate = speed; if player.rate != 0 { player.rate = speed } }
    func set(volume: Double) { player.volume = Float(volume) }
    func set(muted: Bool) { player.isMuted = muted }
    func set(fills: Bool) { surface.videoGravity = fills ? .resizeAspectFill : .resizeAspect }
    func choose(audio: Track) { if let audioGroup { player.currentItem?.select(audioGroup.options[audio.id], in: audioGroup) } }
    func choose(subtitle: Track?) { if let subtitleGroup { player.currentItem?.select(subtitle.map { subtitleGroup.options[$0.id] }, in: subtitleGroup) } }

    func stop() {
        player.pause()
        if let clock { player.removeTimeObserver(clock) }
        clock = nil
        observers = []
        player.replaceCurrentItem(with: nil)
    }
}
