import AVKit
import SwiftUI
import UniformTypeIdentifiers

struct PlayerView: View {
    @Environment(Library.self) private var library
    let file: LibraryFile
    @State var model: PlayerModel
    @State private var controls = true
    @State private var held = false
    @State private var activity = 0
    @State private var nudge: Nudge?
    private struct Nudge: Equatable { let forward: Bool; let id = UUID() }

    private var showing: Bool { controls || !model.playing || held }

    var body: some View {
        ZStack {
            PlayerSurface(model: model, doubleTap: doubleTap, tap: { controls.toggle(); activity += 1 }, key: key)
            if file.isAudio { Image(systemName: "waveform").font(.system(size: 96, weight: .ultraLight)).foregroundStyle(.tertiary).offset(y: -120).allowsHitTesting(false) }
            if let nudge {
                Image(systemName: nudge.forward ? "10.arrow.trianglehead.clockwise" : "10.arrow.trianglehead.counterclockwise")
                    .font(.system(size: 32, weight: .medium)).frame(width: 88, height: 88).glassEffect(.regular, in: .circle)
                    .frame(maxWidth: .infinity, alignment: nudge.forward ? .trailing : .leading).padding(.horizontal, 96)
                    .allowsHitTesting(false).transition(.opacity).id(nudge.id)
            }
            VStack {
                Spacer()
                if let line = model.addedLine {
                    Text(line).font(.system(size: 26, weight: .medium)).multilineTextAlignment(.center)
                        .shadow(color: .black, radius: 1).shadow(color: .black.opacity(0.9), radius: 4)
                        .padding(.horizontal, 80).padding(.bottom, showing ? 128 : 48)
                }
            }
            .allowsHitTesting(false)
            chrome.opacity(showing ? 1 : 0).allowsHitTesting(showing)
        }
        .foregroundStyle(.white)
        .animation(.easeOut(duration: 0.2), value: showing)
        .animation(.easeOut(duration: 0.15), value: nudge)
        .background { Button("Back") { library.open = nil }.keyboardShortcut(.cancelAction).hidden() }
        .onContinuousHover { phase in if case .active = phase { controls = true; activity += 1 } }
        .task(id: activity) {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, model.playing, !held else { return }
            controls = false
            NSCursor.setHiddenUntilMouseMoves(true)
        }
        .onChange(of: model.playing) { activity += 1 }
        .task(id: nudge) {
            guard nudge != nil else { return }
            try? await Task.sleep(for: .seconds(0.6))
            if !Task.isCancelled { nudge = nil }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                record()
            }
        }
        .onDisappear { record(); model.stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in record() }
    }

    private func record() { if file.isVideo { library.record(file, seconds: model.time, duration: model.duration) } }

    private func skip(_ seconds: Double) {
        model.skip(seconds)
        nudge = Nudge(forward: seconds > 0)
        activity += 1
    }

    /// Left third back, right third forward, middle for full screen.
    private func doubleTap(_ across: Double) {
        if across < 1 / 3 { skip(-10) } else if across > 2 / 3 { skip(10) } else { NSApp.keyWindow?.toggleFullScreen(nil) }
    }

    private func key(_ event: NSEvent) -> Bool {
        switch event.specialKey {
        case .leftArrow: skip(-10)
        case .rightArrow: skip(10)
        case .upArrow: model.volume = min(model.volume + 0.1, 1); controls = true; activity += 1
        case .downArrow: model.volume = max(model.volume - 0.1, 0); controls = true; activity += 1
        default:
            switch event.charactersIgnoringModifiers?.lowercased() {
            case " ": model.togglePlay()
            case "f": NSApp.keyWindow?.toggleFullScreen(nil)
            case "m": model.muted.toggle()
            case "z": model.fills.toggle()
            case "0": model.zoom(to: 1)
            default: return false
            }
        }
        return true
    }

    // MARK: Controls

    private var chrome: some View {
        ZStack {
            LinearGradient(stops: [.init(color: .black.opacity(0.35), location: 0), .init(color: .clear, location: 0.25),
                                   .init(color: .clear, location: 0.65), .init(color: .black.opacity(0.6), location: 1)],
                           startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
            HStack(spacing: 56) {
                round("Skip back ten seconds", "10.arrow.trianglehead.counterclockwise", 64, 24) { skip(-10) }
                round(model.playing ? "Pause" : "Play", model.playing ? "pause.fill" : "play.fill", 96, 44) { model.togglePlay() }
                round("Skip forward ten seconds", "10.arrow.trianglehead.clockwise", 64, 24) { skip(10) }
            }
            VStack(spacing: 12) {
                HStack { left; Spacer(); right }
                Spacer()
                HStack(alignment: .bottom) {
                    Text(file.title).font(.system(size: 26, weight: .bold)).lineLimit(1)
                    Spacer(minLength: 24)
                    menus
                }
                timeline
            }
            .padding(16)
        }
    }

    private var left: some View {
        HStack(spacing: 4) {
            icon("Back to the library", "chevron.left") { library.open = nil }
            if file.isVideo {
                if model.canFloat { icon("Picture in picture", "pip.enter") { model.toggleFloat() } }
                icon(model.fills ? "Show the whole picture" : "Fill the window", model.fills ? "rectangle.arrowtriangle.2.inward" : "rectangle.arrowtriangle.2.outward") { model.fills.toggle() }
            }
            icon("Full screen", "arrow.up.left.and.arrow.down.right") { NSApp.keyWindow?.toggleFullScreen(nil) }
            if model.zoom > 1 {
                Button { model.zoom(to: 1) } label: {
                    Text("\(model.zoom, format: .number.precision(.fractionLength(1)))×").monospacedDigit().font(.system(size: 13, weight: .semibold)).frame(height: 28).padding(.horizontal, 6).contentShape(.rect)
                }
                .buttonStyle(.plain).help("Back to normal size")
            }
        }
        .pill()
    }

    private var right: some View {
        HStack(spacing: 8) {
            TrackSlider(label: "Volume", value: model.muted ? 0 : model.volume, step: 0.1) { value, _ in model.volume = value }.frame(width: 120)
            icon(model.muted ? "Unmute" : "Mute", model.muted || model.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill") { model.muted.toggle() }
        }
        .padding(.leading, 8)
        .pill()
    }

    private var menus: some View {
        HStack(spacing: 4) {
            if file.isVideo {
                menu("Subtitles", "captions.bubble") {
                    check("Off", model.chosenSubtitle == nil && !model.showsAdded) { model.choose(subtitle: nil) }
                    ForEach(model.subtitles) { option in
                        check(option.name, model.chosenSubtitle == option) { model.choose(subtitle: option) }
                    }
                    if model.added != nil { check("Added File", model.showsAdded) { model.showAdded() } }
                    Divider()
                    Button("Add Subtitle File…", action: addSubtitles)
                }
            }
            menu("Language", "waveform") {
                if model.audio.count < 2 { Text(model.audio.first?.name ?? "One audio track") }
                else { ForEach(model.audio) { option in check(option.name, model.chosenAudio == option) { model.choose(audio: option) } } }
            }
            menu("Speed", "gauge.with.dots.needle.67percent") {
                ForEach([0.5, 0.75, 1, 1.25, 1.5, 2] as [Float], id: \.self) { speed in
                    check(speed == 1 ? "Normal" : "\(speed.formatted())×", model.speed == speed) { model.speed = speed }
                }
            }
        }
        .pill()
    }

    private var timeline: some View {
        HStack(spacing: 8) {
            Text(Self.clock(model.time)).frame(minWidth: 40, alignment: .leading)
            TrackSlider(label: "Position", value: model.duration > 0 ? model.time / model.duration : 0, step: 10 / max(model.duration, 10)) { value, editing in
                held = editing
                model.seek(to: value * model.duration)
                activity += 1
            }
            Text("-" + Self.clock(model.duration - model.time)).frame(minWidth: 48, alignment: .trailing)
        }
        .font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.85))
        .padding(.horizontal, 16).frame(height: 33)
        .glassEffect(.regular, in: .capsule)
    }

    static func clock(_ seconds: Double) -> String {
        let all = Int(max(seconds.isFinite ? seconds : 0, 0).rounded(.down)), hours = all / 3600
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, all / 60 % 60, all % 60) : String(format: "%02d:%02d", all / 60, all % 60)
    }

    private func addSubtitles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["srt", "vtt"].compactMap { UTType(filenameExtension: $0) }
        panel.prompt = "Add"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), model.add(subtitles: data) else {
            library.message = "No subtitles were found in that file. Choose an SRT or VTT file."
            return
        }
    }

    private func round(_ label: String, _ symbol: String, _ size: CGFloat, _ glyph: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: glyph, weight: .medium)).contentTransition(.identity).frame(width: size, height: size).contentShape(.circle)
        }
        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).help(label).accessibilityLabel(label)
    }

    private func icon(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(width: 32, height: 28).contentShape(.rect) }
            .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }

    private func menu(_ label: String, _ symbol: String, @ViewBuilder content: () -> some View) -> some View {
        Menu(content: content) { Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(width: 32, height: 28).contentShape(.rect) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help(label).accessibilityLabel(label)
    }

    private func check(_ label: String, _ on: Bool, action: @escaping () -> Void) -> some View {
        Toggle(label, isOn: Binding(get: { on }, set: { _ in action() }))
    }
}

private extension View {
    func pill() -> some View { padding(.horizontal, 8).frame(height: 37).glassEffect(.regular, in: .capsule) }
}

/// A white track with a wide knob. `change` gets the new value and whether the drag is still going.
private struct TrackSlider: View {
    let label: String
    let value: Double
    let step: Double
    let change: (Double, Bool) -> Void
    @State private var dragging: Double?

    var body: some View {
        GeometryReader { space in
            let at = min(max(dragging ?? value, 0), 1), room = space.size.width - 20
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25)).frame(height: 5)
                Capsule().fill(.white).frame(width: room * at + 10, height: 5)
                Capsule().fill(.white).frame(width: 20, height: 14).offset(x: room * at)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { let new = min(max(($0.location.x - 10) / room, 0), 1); dragging = new; change(new, true) }
                .onEnded { _ in if let dragging { change(dragging, false) }; dragging = nil })
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(value.formatted(.percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { change(min(max(value + ($0 == .increment ? step : -step), 0), 1), false) }
    }
}

/// Draws the film, and turns taps, pinches, drags and keys into actions.
private struct PlayerSurface: NSViewRepresentable {
    let model: PlayerModel
    let doubleTap: (Double) -> Void
    let tap: () -> Void
    let key: (NSEvent) -> Bool

    func makeNSView(context: Context) -> Surface { let view = Surface(model: model); updateNSView(view, context: context); return view }
    func updateNSView(_ view: Surface, context: Context) { view.doubleTap = doubleTap; view.tap = tap; view.key = key }

    final class Surface: NSView {
        let model: PlayerModel
        var doubleTap: (Double) -> Void = { _ in }
        var tap: () -> Void = {}
        var key: (NSEvent) -> Bool = { _ in false }

        init(model: PlayerModel) {
            self.model = model
            super.init(frame: .zero)
            wantsLayer = true
            layer?.masksToBounds = true
            layer?.addSublayer(model.layer)
        }
        required init?(coder: NSCoder) { nil }

        override var acceptsFirstResponder: Bool { true }
        override func viewDidMoveToWindow() { DispatchQueue.main.async { [weak self] in self?.window?.makeFirstResponder(self) } }
        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            model.layer.contentsScale = window?.backingScaleFactor ?? 2
            model.layer.bounds = CGRect(origin: .zero, size: bounds.size)
            model.layer.position = CGPoint(x: bounds.midX, y: bounds.midY)
            CATransaction.commit()
            model.move(by: .zero)
        }

        override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); needsLayout = true }

        override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }
        override func mouseUp(with event: NSEvent) {
            if event.clickCount == 1 { perform(#selector(single), with: nil, afterDelay: NSEvent.doubleClickInterval) }
            else {
                NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(single), object: nil)
                if event.clickCount.isMultiple(of: 2) { doubleTap(convert(event.locationInWindow, from: nil).x / max(bounds.width, 1)) }
            }
        }
        @objc private func single() { tap() }
        override func mouseDragged(with event: NSEvent) { if model.zoom > 1 { model.move(by: CGSize(width: event.deltaX, height: -event.deltaY)) } }
        override func magnify(with event: NSEvent) { model.zoom(by: 1 + event.magnification) }
        override func smartMagnify(with event: NSEvent) { if model.zoom > 1 { model.zoom(to: 1) } else { model.fills.toggle() } }
        override func scrollWheel(with event: NSEvent) {
            if model.zoom > 1 { model.move(by: CGSize(width: event.scrollingDeltaX, height: -event.scrollingDeltaY)) }
        }
        override func keyDown(with event: NSEvent) { if !key(event) { super.keyDown(with: event) } }
    }
}
