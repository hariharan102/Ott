import AVKit
import Observation

@MainActor @Observable
final class PlayerModel {
    let engine: any PlayerEngine
    let id: String
    var layer: CALayer { engine.layer }

    private(set) var time = 0.0
    private(set) var duration = 0.0
    private(set) var playing = false
    private(set) var failed = false
    private(set) var audio: [Track] = []
    private(set) var subtitles: [Track] = []
    private(set) var chosenAudio: Track?
    private(set) var chosenSubtitle: Track?
    private(set) var added: Subtitles?
    var showsAdded = false
    var speed: Float = 1 { didSet { engine.set(speed: speed) } }
    var volume: Double = 1 { didSet { engine.set(volume: volume); if volume > 0 { muted = false } } }
    var muted = false { didSet { engine.set(muted: muted) } }

    /// The picture: whole, or filling the window, and then zoomed and moved by hand.
    var fills = false { didSet { engine.set(fills: fills) } }
    private(set) var zoom = 1.0
    private(set) var pan = CGSize.zero
    static let zoomRange = 1.0...5.0

    @ObservationIgnored private var target: Double?

    init(engine: any PlayerEngine, id: String) {
        self.engine = engine
        self.id = id
        engine.report = { [weak self] in self?.receive($0) }
    }

    private func receive(_ event: PlayerEvent) {
        switch event {
        case .time(let now): if target == nil { time = now }
        case .duration(let length): duration = length
        case .playing(let on): playing = on
        case .failed: failed = true
        case .landed(let place):
            guard let target else { return }
            if abs(place - target) < 1.5 { self.target = nil; return }
            // An earlier skip landed, and the last one is still on its way.
            Task { try? await Task.sleep(for: .seconds(1)); if self.target == target { self.target = nil } }
        }
    }

    func load(from start: Double?) async {
        guard let film = await engine.open(at: start) else { failed = true; return }
        duration = film.duration
        audio = film.audio
        subtitles = film.subtitles
        // The languages picked last time are picked again wherever a film has them.
        choose(audio: remembered("AudioLanguage", in: audio) ?? film.defaultAudio, remember: false)
        choose(subtitle: remembered("SubtitleLanguage", in: subtitles), remember: false)
        added = (try? Data(contentsOf: Subtitles.stored(for: id))).flatMap(Subtitles.init(data:))
        if added != nil, chosenSubtitle == nil { showsAdded = true }
        if let start { time = start }
    }

    func play() { engine.play() }
    func pause() { engine.pause() }
    func stop() { engine.stop() }

    // MARK: Playing

    func togglePlay() {
        if playing { pause() } else {
            if duration > 0, time >= duration - 0.5 { seek(to: 0) }
            play()
        }
    }

    /// Skips add up, so three quick taps move thirty seconds.
    func skip(_ seconds: Double) { seek(to: (target ?? time) + seconds) }

    func seek(to seconds: Double) {
        let new = max(duration > 0 ? min(seconds, duration - 0.1) : seconds, 0)
        target = new
        time = new
        engine.seek(to: new)
    }

    // MARK: Languages

    func choose(audio option: Track?, remember: Bool = true) {
        guard let option else { return }
        engine.choose(audio: option)
        chosenAudio = option
        if remember { UserDefaults.standard.set(option.language, forKey: "AudioLanguage") }
    }

    func choose(subtitle option: Track?, remember: Bool = true) {
        engine.choose(subtitle: option)
        chosenSubtitle = option
        showsAdded = false
        if remember { UserDefaults.standard.set(option?.language, forKey: "SubtitleLanguage") }
    }

    func showAdded() { choose(subtitle: nil, remember: false); showsAdded = true }

    func add(subtitles data: Data) -> Bool {
        guard let parsed = Subtitles(data: data) else { return false }
        let file = Subtitles.stored(for: id)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file)
        added = parsed
        showAdded()
        return true
    }

    var addedLine: String? { showsAdded ? added?.text(at: time) : nil }

    private func remembered(_ key: String, in options: [Track]) -> Track? {
        guard let tag = UserDefaults.standard.string(forKey: key) else { return nil }
        return options.first { $0.language == tag }
    }

    // MARK: Picture

    func zoom(by factor: Double) { zoom(to: zoom * factor) }
    func zoom(to value: Double) {
        zoom = min(max(value, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        if zoom < 1.02 { zoom = 1 }
        move(by: .zero)
    }

    /// Moves a zoomed picture, never past its own edge.
    func move(by delta: CGSize) {
        let room = CGSize(width: layer.bounds.width * (zoom - 1) / 2, height: layer.bounds.height * (zoom - 1) / 2)
        pan.width = min(max(pan.width + delta.width, -room.width), room.width)
        pan.height = min(max(pan.height + delta.height, -room.height), room.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.setAffineTransform(CGAffineTransform(translationX: pan.width, y: pan.height).scaledBy(x: zoom, y: zoom))
        CATransaction.commit()
    }

    var canFloat: Bool { engine.pip != nil }
    func toggleFloat() { if let pip = engine.pip { pip.isPictureInPictureActive ? pip.stopPictureInPicture() : pip.startPictureInPicture() } }
}
