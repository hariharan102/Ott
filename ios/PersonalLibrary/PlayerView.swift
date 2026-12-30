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
    @State private var addingSubtitles = false
    @State private var waiting = true
    private struct Nudge: Equatable { let forward: Bool; let id = UUID() }

    private var stalled: Bool { waiting && model.playing && !held }
    private var showing: Bool { controls || !model.playing || held }

    var body: some View {
        ZStack {
            PlayerSurface(model: model, doubleTap: doubleTap, tap: { controls = !showing; activity += 1 }).ignoresSafeArea()
            if file.isAudio { Image(systemName: "waveform").font(.system(size: 80, weight: .ultraLight)).foregroundStyle(.tertiary).offset(y: -130).allowsHitTesting(false) }
            if let nudge {
                Image(systemName: nudge.forward ? "10.arrow.trianglehead.clockwise" : "10.arrow.trianglehead.counterclockwise")
                    .font(.system(size: 28, weight: .medium)).frame(width: 76, height: 76).glassEffect(.regular, in: .circle)
                    .frame(maxWidth: .infinity, alignment: nudge.forward ? .trailing : .leading).padding(.horizontal, 32)
                    .allowsHitTesting(false).transition(.opacity).id(nudge.id)
            }
            VStack {
                Spacer()
                if let line = model.addedLine {
                    Text(line).font(.system(size: 20, weight: .medium)).multilineTextAlignment(.center)
                        .shadow(color: .black, radius: 1).shadow(color: .black.opacity(0.9), radius: 4)
                        .padding(.horizontal, 40).padding(.bottom, showing ? 104 : 24)
                }
            }
            .allowsHitTesting(false)
            chrome.opacity(showing ? 1 : 0).allowsHitTesting(showing)
            if stalled { ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false).accessibilityLabel("Loading") }
        }
        .foregroundStyle(.white)
        .animation(.easeOut(duration: 0.2), value: showing)
        .animation(.easeOut(duration: 0.15), value: nudge)
        .statusBarHidden(!showing).persistentSystemOverlays(showing ? .automatic : .hidden)
        .task(id: activity) {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, model.playing, !held else { return }
            controls = false
        }
        .onChange(of: model.playing) { activity += 1 }
        .task(id: model.time) {
            // Playing, but the clock stands still: more of the film is on its way.
            if model.time > 0 { waiting = false }
            try? await Task.sleep(for: .seconds(0.8))
            if !Task.isCancelled { waiting = true }
        }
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
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in record() }
        .fileImporter(isPresented: $addingSubtitles, allowedContentTypes: ["srt", "vtt"].compactMap { UTType(filenameExtension: $0) } + [.text]) { result in
            guard case .success(let url) = result else { return }
            guard let data = url.reading({ try? Data(contentsOf: url) }), model.add(subtitles: data) else {
                library.message = "No subtitles were found in that file. Choose an SRT or VTT file."
                return
            }
        }
    }

    private func record() { if file.isVideo { library.record(file, seconds: model.time, duration: model.duration) } }

    private func skip(_ seconds: Double) {
        model.skip(seconds)
        nudge = Nudge(forward: seconds > 0)
        activity += 1
    }

    /// Left third back, right third forward, middle to fill the screen.
    private func doubleTap(_ across: Double) {
        if across < 1 / 3 { skip(-10) } else if across > 2 / 3 { skip(10) } else if model.zoom > 1 { model.zoom(to: 1) } else { model.fills.toggle() }
    }

    // MARK: Controls

    private var chrome: some View {
        ZStack {
            LinearGradient(stops: [.init(color: .black.opacity(0.5), location: 0), .init(color: .black.opacity(0.15), location: 0.3),
                                   .init(color: .black.opacity(0.15), location: 0.6), .init(color: .black.opacity(0.65), location: 1)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea().allowsHitTesting(false)
            HStack(spacing: 40) {
                round("Skip back ten seconds", "10.arrow.trianglehead.counterclockwise", 56, 23) { skip(-10) }
                if stalled { Color.clear.frame(width: 80, height: 80) }
                else { round(model.playing ? "Pause" : "Play", model.playing ? "pause.fill" : "play.fill", 80, 36) { model.togglePlay(); activity += 1 } }
                round("Skip forward ten seconds", "10.arrow.trianglehead.clockwise", 56, 23) { skip(10) }
            }
            VStack(spacing: 10) {
                HStack { left; Spacer(); right }
                Spacer()
                HStack(alignment: .bottom) {
                    Text(file.title).font(.system(size: 22, weight: .bold)).lineLimit(2)
                    Spacer(minLength: 16)
                    menus
                }
                timeline
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
    }

    private var left: some View {
        HStack(spacing: 10) {
            icon("Close", "xmark") { library.open = nil }.pill()
            if file.isVideo {
                HStack(spacing: 2) {
                    if model.canFloat { icon("Picture in picture", "pip.enter") { model.toggleFloat() } }
                    icon(model.fills ? "Show the whole picture" : "Fill the screen", model.fills ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") { model.fills.toggle(); activity += 1 }
                    if model.zoom > 1 {
                        Button { model.zoom(to: 1) } label: {
                            Text("\(model.zoom, format: .number.precision(.fractionLength(1)))×").monospacedDigit().font(.system(size: 14, weight: .semibold)).frame(height: 44).padding(.horizontal, 8).contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityLabel("Back to normal size")
                    }
                }
                .pill()
            }
        }
    }

    private var right: some View {
        icon(model.muted ? "Unmute" : "Mute", model.muted ? "speaker.slash.fill" : "speaker.wave.2.fill") { model.muted.toggle(); activity += 1 }.pill()
    }

    private var menus: some View {
        HStack(spacing: 2) {
            if file.isVideo {
                menu("Subtitles", "captions.bubble") {
                    check("Off", model.chosenSubtitle == nil && !model.showsAdded) { model.choose(subtitle: nil) }
                    ForEach(model.subtitles) { option in check(option.name, model.chosenSubtitle == option) { model.choose(subtitle: option) } }
                    if model.added != nil { check("Added File", model.showsAdded) { model.showAdded() } }
                    Divider()
                    Button("Add Subtitle File", systemImage: "plus") { addingSubtitles = true }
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
        HStack(spacing: 10) {
            Text(Self.clock(model.time)).frame(minWidth: 40, alignment: .leading)
            TrackSlider(label: "Position", value: model.duration > 0 ? model.time / model.duration : 0, step: 10 / max(model.duration, 10)) { value, editing in
                held = editing
                model.seek(to: value * model.duration)
                activity += 1
            }
            Text("-" + Self.clock(model.duration - model.time)).frame(minWidth: 48, alignment: .trailing)
        }
        .font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.9))
        .padding(.horizontal, 16).frame(height: 40)
        .glassEffect(.regular, in: .capsule)
    }

    static func clock(_ seconds: Double) -> String {
        let all = Int(max(seconds.isFinite ? seconds : 0, 0).rounded(.down)), hours = all / 3600
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, all / 60 % 60, all % 60) : String(format: "%02d:%02d", all / 60, all % 60)
    }

    private func round(_ label: String, _ symbol: String, _ size: CGFloat, _ glyph: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: glyph, weight: .medium)).contentTransition(.identity).frame(width: size, height: size).contentShape(.circle)
        }
        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(label)
    }

    private func icon(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44).contentShape(.rect) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func menu(_ label: String, _ symbol: String, @ViewBuilder content: () -> some View) -> some View {
        Menu(content: content) { Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44).contentShape(.rect) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func check(_ label: String, _ on: Bool, action: @escaping () -> Void) -> some View {
        Toggle(label, isOn: Binding(get: { on }, set: { _ in action(); activity += 1 }))
    }
}

private extension View {
    func pill() -> some View { frame(height: 44).glassEffect(.regular, in: .capsule) }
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
            let at = min(max(dragging ?? value, 0), 1), room = max(space.size.width - 24, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25)).frame(height: 6)
                Capsule().fill(.white).frame(width: room * at + 12, height: 6)
                Capsule().fill(.white).frame(width: 24, height: 16).offset(x: room * at)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { let new = min(max(($0.location.x - 12) / room, 0), 1); dragging = new; change(new, true) }
                .onEnded { _ in if let dragging { change(dragging, false) }; dragging = nil })
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(value.formatted(.percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { change(min(max(value + ($0 == .increment ? step : -step), 0), 1), false) }
    }
}

/// Draws the film, and turns taps, pinches and drags into actions.
private struct PlayerSurface: UIViewRepresentable {
    let model: PlayerModel
    let doubleTap: (Double) -> Void
    let tap: () -> Void

    func makeUIView(context: Context) -> Surface { let view = Surface(model: model); updateUIView(view, context: context); return view }
    func updateUIView(_ view: Surface, context: Context) { view.doubleTap = doubleTap; view.tap = tap }

    final class Surface: UIView {
        let model: PlayerModel
        var doubleTap: (Double) -> Void = { _ in }
        var tap: () -> Void = {}

        init(model: PlayerModel) {
            self.model = model
            super.init(frame: .zero)
            clipsToBounds = true
            layer.addSublayer(model.layer)
            let twice = UITapGestureRecognizer(target: self, action: #selector(twice(_:)))
            twice.numberOfTapsRequired = 2
            let once = UITapGestureRecognizer(target: self, action: #selector(once(_:)))
            once.require(toFail: twice)
            for gesture in [twice, once, UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:))), UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))] { addGestureRecognizer(gesture) }
        }
        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            model.layer.contentsScale = traitCollection.displayScale
            model.layer.bounds = CGRect(origin: .zero, size: bounds.size)
            model.layer.position = CGPoint(x: bounds.midX, y: bounds.midY)
            CATransaction.commit()
            model.move(by: .zero)
        }

        @objc private func twice(_ gesture: UITapGestureRecognizer) { doubleTap(gesture.location(in: self).x / max(bounds.width, 1)) }
        @objc private func once(_ gesture: UITapGestureRecognizer) { tap() }
        @objc private func pinch(_ gesture: UIPinchGestureRecognizer) { model.zoom(by: gesture.scale); gesture.scale = 1 }
        @objc private func drag(_ gesture: UIPanGestureRecognizer) {
            guard model.zoom > 1 else { return }
            let moved = gesture.translation(in: self)
            gesture.setTranslation(.zero, in: self)
            model.move(by: CGSize(width: moved.x, height: moved.y))
        }
    }
}
