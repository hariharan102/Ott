import AVKit
import MPV
#if os(iOS)
import UIKit
#endif

/// Plays MKV and the other files Apple's player cannot open.
@MainActor
final class MPVEngine: PlayerEngine {
    private let surface = Screen()
    var layer: CALayer { surface }
    var report: ((PlayerEvent) -> Void)?
    /// Apple offers picture in picture only for its own player.
    var pip: AVPictureInPictureController? { nil }

    private var core: Core?
    private var opening: CheckedContinuation<Film?, Never>?
    #if os(macOS)
    private var awake: NSObjectProtocol?
    #else
    private var video: Int?
    private var watching: [NSObjectProtocol] = []
    #endif
    private let url: URL

    init(url: URL, cookies: [HTTPCookie]) {
        self.url = url
        core = Core(picture: surface.picture, cookies: cookies)
        core?.report = { [weak self] event in Task { @MainActor in self?.receive(event) } }
        #if os(iOS)
        // An iPhone app may not draw while it is out of sight, so the picture is let go and taken up again.
        watching = [(UIApplication.didEnterBackgroundNotification, false), (UIApplication.willEnterForegroundNotification, true)].map { name, on in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let video = self.video else { return }
                    if !on { self.pause() }
                    self.core?.send("set", "vid", on ? String(video) : "no")
                }
            }
        }
        #endif
    }

    func open(at start: Double?) async -> Film? {
        guard let core else { return nil }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { waiting in
                opening = waiting
                core.send("loadfile", url.absoluteString, "replace", "-1", "start=\(start ?? 0)")
            }
        } onCancel: { Task { @MainActor in self.opened(nil) } }
    }

    private func opened(_ film: Film?) { opening?.resume(returning: film); opening = nil }

    private func receive(_ event: Core.Event) {
        switch event {
        case .opened(let film, let video):
            // Drawing starts only now that the picture has its size, because mpv never looks at it again.
            if let video {
                surface.set(video: video.size)
                #if os(iOS)
                self.video = video.id
                #endif
                core?.send("set", "vid", String(video.id))
            }
            opened(film)
        case .ended: if opening != nil { opened(nil) } else { report?(.failed) }
        case .player(let event):
            if case .playing(let on) = event { stayAwake(on) }
            report?(event)
        }
    }

    private func stayAwake(_ on: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = on
        #else
        if on, awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Playing a film") }
        else if !on, let held = awake { ProcessInfo.processInfo.endActivity(held); awake = nil }
        #endif
    }

    func play() { core?.send("set", "pause", "no") }
    func pause() { core?.send("set", "pause", "yes") }
    func seek(to seconds: Double) { core?.send("seek", String(seconds), "absolute+exact") }
    func set(speed: Float) { core?.send("set", "speed", String(speed)) }
    func set(volume: Double) { core?.send("set", "volume", String(volume * 100)) }
    func set(muted: Bool) { core?.send("set", "mute", muted ? "yes" : "no") }
    func set(fills: Bool) { surface.fills = fills }
    func choose(audio: Track) { core?.send("set", "aid", String(audio.id)) }
    func choose(subtitle: Track?) { core?.send("set", "sid", subtitle.map { String($0.id) } ?? "no") }

    /// The size mpv believes it is drawing at, in pixels.
    func drawnSize() -> CGSize { core?.drawnSize() ?? .zero }

    func stop() {
        opened(nil)
        stayAwake(false)
        report = nil
        #if os(iOS)
        watching.forEach(NotificationCenter.default.removeObserver)
        watching = []
        #endif
        core?.close()
        core = nil
    }

    /// "eng", "fre" and "ta-IN" become "en", "fr" and "ta".
    nonisolated static func language(_ code: String?) -> String? {
        guard let code, !code.isEmpty, code != "und" else { return nil }
        // The older three-letter codes MKV files still use, which Foundation does not know.
        let old = ["alb": "sq", "arm": "hy", "baq": "eu", "bur": "my", "chi": "zh", "cze": "cs", "dut": "nl", "fre": "fr", "geo": "ka", "ger": "de",
                   "gre": "el", "ice": "is", "mac": "mk", "mao": "mi", "may": "ms", "per": "fa", "rum": "ro", "slo": "sk", "tib": "bo", "wel": "cy"]
        let base = code.split(whereSeparator: { $0 == "-" || $0 == "_" })[0].lowercased()
        return old[base] ?? Locale.LanguageCode(base).identifier(.alpha2) ?? base
    }

    nonisolated static func name(title: String?, language: String?, number: Int, forced: Bool) -> String {
        let spoken = language.flatMap { Locale.current.localizedString(forLanguageCode: $0) }
        var name = title.flatMap { $0.isEmpty ? nil : $0 } ?? spoken ?? "Track \(number)"
        if let spoken, !name.localizedCaseInsensitiveContains(spoken) { name = "\(spoken) (\(name))" }
        if forced, !name.localizedCaseInsensitiveContains("forced") { name += " (forced)" }
        return name
    }
}

/// The mpv handle. Commands are queued without waiting, and events are read on their own queue.
private final class Core: @unchecked Sendable {
    enum Event { case opened(Film, (id: Int, size: CGSize)?), ended, player(PlayerEvent) }

    var report: (@Sendable (Event) -> Void)?
    private let handle: OpaquePointer
    private let picture: MetalLayer
    private let queue = DispatchQueue(label: "local.personallibrary.mac.mpv", qos: .userInitiated)
    private var closed = false  // read and written on `queue`

    init?(picture: MetalLayer, cookies: [HTTPCookie]) {
        guard let handle = mpv_create() else { return nil }
        self.handle = handle
        self.picture = picture
        var window = Int64(Int(bitPattern: Unmanaged.passUnretained(picture).toOpaque()))
        mpv_set_option(handle, "wid", MPV_FORMAT_INT64, &window)
        var options = [
            "vo": "gpu-next", "gpu-api": "vulkan", "gpu-context": "moltenvk", "hwdec": "videotoolbox",
            // The light drawing path: half the graphics load and memory of the default. Peak detection keeps HDR colours right.
            "profile": "fast", "hdr-compute-peak": "yes", "hwdec-extra-frames": "2", "swapchain-depth": "2",
            // Read ahead enough for a slow moment on the network, not the 200 MB mpv would take.
            "demuxer-max-bytes": "64MiB", "demuxer-max-back-bytes": "16MiB",
            "pause": "yes", "keep-open": "yes", "sid": "no", "vid": "no", "volume-max": "100",
            // The app has its own controls and settings, and a film may not open other files or addresses.
            "config": "no", "osc": "no", "load-scripts": "no", "ytdl": "no", "input-default-bindings": "no", "input-media-keys": "no",
            "access-references": "no", "sub-auto": "no", "audio-file-auto": "no", "cover-art-auto": "no", "stream-lavf-o": "max_redirects=0",
            // This build leaves certificates unchecked unless told otherwise.
            "tls-verify": "yes",
        ]
        #if os(macOS)
        options["tls-ca-file"] = "/etc/ssl/cert.pem"
        #else
        // An iPhone keeps its own list out of reach, so the app brings the Mac's. Without one, nothing secure would open.
        options["tls-ca-file"] = Bundle.main.path(forResource: "cert", ofType: "pem")
        #endif
        if !cookies.isEmpty { options["http-header-fields"] = "Cookie: " + cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ") }
        #if DEBUG
        for pair in (ProcessInfo.processInfo.environment["LIBRARY_MPV_OPTIONS"] ?? "").split(separator: ",") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            if parts.count == 2 { options[parts[0]] = parts[1] }
        }
        #endif
        // The profile comes first, so the settings after it win.
        for (name, value) in options.sorted(by: { ($0.key != "profile" ? 1 : 0, $0.key) < ($1.key != "profile" ? 1 : 0, $1.key) }) {
            let result = mpv_set_option_string(handle, name, value)
            if result < 0 { NSLog("The player refused the setting %@: %s", name, mpv_error_string(result)) }
        }
        guard mpv_initialize(handle) >= 0 else { mpv_terminate_destroy(handle); return nil }
        #if DEBUG
        mpv_request_log_messages(handle, ProcessInfo.processInfo.environment["LIBRARY_MPV_LOG"] ?? "warn")
        #endif
        mpv_observe_property(handle, 0, "time-pos", MPV_FORMAT_DOUBLE)
        mpv_observe_property(handle, 0, "duration", MPV_FORMAT_DOUBLE)
        mpv_observe_property(handle, 0, "pause", MPV_FORMAT_FLAG)
        // Kept alive by mpv until `close`.
        mpv_set_wakeup_callback(handle, { Unmanaged<Core>.fromOpaque($0!).takeUnretainedValue().wake() }, Unmanaged.passRetained(self).toOpaque())
    }

    func send(_ words: String...) {
        var words: [UnsafePointer<CChar>?] = words.map { UnsafePointer(strdup($0)) } + [nil]
        defer { words.forEach { free(UnsafeMutablePointer(mutating: $0)) } }
        mpv_command_async(handle, 0, &words)
    }

    /// Ends playback away from the main thread, which mpv may need while it lets go of the layer.
    func close() {
        mpv_set_wakeup_callback(handle, nil, nil)
        queue.async { [self] in
            closed = true
            mpv_terminate_destroy(handle)
            Unmanaged.passUnretained(self).release()
        }
    }

    private func wake() { queue.async { [weak self] in self?.read() } }

    private func read() {
        while !closed, let event = mpv_wait_event(handle, 0)?.pointee, event.event_id != MPV_EVENT_NONE {
            switch event.event_id {
            case MPV_EVENT_FILE_LOADED: report?(.opened(film(), video()))
            case MPV_EVENT_END_FILE:
                if event.data.assumingMemoryBound(to: mpv_event_end_file.self).pointee.reason == MPV_END_FILE_REASON_ERROR { report?(.ended) }
            case MPV_EVENT_PLAYBACK_RESTART: report?(.player(.landed(number("time-pos") ?? 0)))
            case MPV_EVENT_PROPERTY_CHANGE:
                let property = event.data.assumingMemoryBound(to: mpv_event_property.self).pointee
                guard let data = property.data else { continue }
                switch (String(cString: property.name), property.format) {
                case ("time-pos", MPV_FORMAT_DOUBLE): report?(.player(.time(data.load(as: Double.self))))
                case ("duration", MPV_FORMAT_DOUBLE): report?(.player(.duration(data.load(as: Double.self))))
                case ("pause", MPV_FORMAT_FLAG): report?(.player(.playing(data.load(as: CInt.self) == 0)))
                default: break
                }
            case MPV_EVENT_LOG_MESSAGE:
                let message = event.data.assumingMemoryBound(to: mpv_event_log_message.self).pointee
                NSLog("mpv %s: %s", message.prefix, message.text)
            default: break
            }
        }
    }

    private func film() -> Film {
        var film = Film(duration: number("duration") ?? 0, audio: [], subtitles: [], defaultAudio: nil), forced: [Track] = []
        for index in 0..<Int(number("track-list/count") ?? 0) {
            func value(_ key: String) -> String? { text("track-list/\(index)/\(key)") }
            guard let kind = value("type"), kind != "video", let id = value("id").flatMap(Int.init) else { continue }
            let language = MPVEngine.language(value("lang")), only = value("forced") == "yes"
            let track = Track(id: id, name: MPVEngine.name(title: value("title"), language: language, number: id, forced: only), language: language)
            if kind == "audio" { film.audio.append(track); if value("selected") == "yes" { film.defaultAudio = track } }
            else if only { forced.append(track) } else { film.subtitles.append(track) }
        }
        film.subtitles += forced
        film.defaultAudio = film.defaultAudio ?? film.audio.first
        return film
    }

    /// The first video track, and the size its picture has with square pixels.
    private func video() -> (id: Int, size: CGSize)? {
        for index in 0..<Int(number("track-list/count") ?? 0) where text("track-list/\(index)/type") == "video" {
            guard let id = number("track-list/\(index)/id") else { continue }
            func value(_ key: String) -> Double { number("track-list/\(index)/demux-\(key)") ?? 0 }
            let shape = value("par"), size = CGSize(width: value("w") * (shape > 0 ? shape : 1), height: value("h"))
            let turned = Int(value("rotation")) % 180 != 0
            return (Int(id), turned ? CGSize(width: size.height, height: size.width) : size)
        }
        return nil
    }

    func drawnSize() -> CGSize { CGSize(width: number("osd-width") ?? 0, height: number("osd-height") ?? 0) }

    private func number(_ name: String) -> Double? {
        var value = 0.0
        return mpv_get_property(handle, name, MPV_FORMAT_DOUBLE, &value) >= 0 ? value : nil
    }

    private func text(_ name: String) -> String? {
        guard let value = mpv_get_property_string(handle, name) else { return nil }
        defer { mpv_free(value) }
        return String(cString: value)
    }
}

/// Holds the picture and fits it to the window. mpv draws at one size, and Core Animation does the rest,
/// so changing the window costs no drawing.
private final class Screen: CALayer {
    let picture = MetalLayer()
    var fills = false { didSet { arrange() } }

    override init() { super.init(); addSublayer(picture); set(video: .zero) }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }

    override var bounds: CGRect { didSet { arrange() } }

    /// Sharp enough for the display and for subtitles, and never larger than either needs.
    func set(video: CGSize) {
        let video = video.width > 0 && video.height > 0 ? video : CGSize(width: 1920, height: 1080)
        #if os(iOS)
        // Lying down, which is how a film is watched.
        let native = UIScreen.main.nativeBounds.size, points = CGSize(width: max(native.width, native.height), height: min(native.width, native.height)), dots = 1.0
        #else
        let screen = NSScreen.main, points = screen?.frame.size ?? CGSize(width: 1920, height: 1080), dots = screen?.backingScaleFactor ?? 1
        #endif
        let scale = min(max(1, 1920 / video.width), points.width * dots / video.width, points.height * dots / video.height)
        picture.bounds = CGRect(x: 0, y: 0, width: (video.width * scale).rounded(), height: (video.height * scale).rounded())
        picture.drawableSize = picture.bounds.size
        arrange()
    }

    private func arrange() {
        guard bounds.width > 0, bounds.height > 0, picture.bounds.width > 0 else { return }
        let across = bounds.width / picture.bounds.width, down = bounds.height / picture.bounds.height
        let scale = fills ? max(across, down) : min(across, down)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.position = CGPoint(x: bounds.midX, y: bounds.midY)
        picture.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        CATransaction.commit()
    }
}

private final class MetalLayer: CAMetalLayer {
    override init() { super.init(); framebufferOnly = true; backgroundColor = CGColor(gray: 0, alpha: 1) }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }

    /// MoltenVK briefly asks for a 1×1 picture, which would show as a flicker (mpv pull request 13651).
    override var drawableSize: CGSize {
        get { super.drawableSize }
        set { if newValue.width > 1, newValue.height > 1 { super.drawableSize = newValue } }
    }
}
