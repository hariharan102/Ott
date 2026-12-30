import AVKit
import MediaPlayer
import SwiftUI

/// The whole screen for one song, lit by its cover.
struct NowPlaying: View {
    @Environment(Music.self) private var music
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var listing = false

    var body: some View {
        if let song = player.current {
            VStack(spacing: 0) {
                Button { dismiss() } label: { Capsule().fill(.white.opacity(0.45)).frame(width: 40, height: 5).frame(maxWidth: .infinity, minHeight: 36).contentShape(.rect) }
                    .buttonStyle(.plain).accessibilityLabel("Close the player")
                if listing { queue(song) } else { sleeve(song) }
                controls
            }
            .padding(.horizontal, 28).padding(.bottom, 8)
            .foregroundStyle(.white).environment(\.colorScheme, .dark)
            .background {
                Color.black.ignoresSafeArea()
                Cover(song: song).blur(radius: 70, opaque: true).saturation(1.3).overlay(.black.opacity(0.38)).ignoresSafeArea().animation(.easeInOut(duration: 0.6), value: song.id)
            }
            .preferredColorScheme(.dark)
            #if DEBUG
            .onAppear { listing = ProcessInfo.processInfo.environment["MUSIC_TEST_QUEUE"] != nil }
            #endif
        }
    }

    private func sleeve(_ song: Song) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 8)
            // It draws back a little while the music stands still.
            Cover(song: song).aspectRatio(1, contentMode: .fit).sleeve(12).shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                .scaleEffect(player.playing ? 1 : 0.8).animation(.spring(duration: 0.45, bounce: 0.25), value: player.playing)
            Spacer(minLength: 8)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).font(.system(size: 22, weight: .bold))
                    Text(song.artist).font(.system(size: 20)).opacity(0.65)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                corner(song)
            }
            .padding(.bottom, 12)
        }
    }

    private func corner(_ song: Song) -> some View {
        let on = music.isKept(song)
        return HStack(spacing: 10) {
            Button(on ? "Undo favourite" : "Favourite", systemImage: on ? "star.fill" : "star") { music.toggleKept(song) }
                .labelStyle(.iconOnly).font(.system(size: 16, weight: .semibold)).frame(width: 34, height: 34).background(.white.opacity(0.16), in: .circle).frame(width: 40, height: 44)
            Menu { SongActions(song: song) } label: { Image(systemName: "ellipsis").font(.system(size: 16, weight: .bold)).frame(width: 34, height: 34).background(.white.opacity(0.16), in: .circle).frame(width: 40, height: 44) }
                .accessibilityLabel("More")
        }
        .buttonStyle(PressStyle())
    }

    private func queue(_ song: Song) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Cover(song: song).frame(width: 68, height: 68).sleeve(8)
                VStack(alignment: .leading, spacing: 1) { Text(song.title).font(.system(size: 17, weight: .semibold)); Text(song.artist).font(.system(size: 15)).opacity(0.65) }.lineLimit(1)
                Spacer(minLength: 0)
                corner(song)
            }
            HStack(spacing: 10) {
                pill("Shuffle", "shuffle", on: player.shuffled) { player.toggleShuffle() }
                pill(["Repeat", "Repeat all", "Repeat one"][step], player.repeats == .one ? "repeat.1" : "repeat", on: player.repeats != .off) { player.repeats = Player.Repeats.allCases[(step + 1) % 3] }
            }
            Text("Continue Playing").font(.system(size: 17, weight: .bold))
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(player.queue.enumerated().dropFirst(player.index + 1)), id: \.offset) { at, next in
                        Button { player.jump(to: at) } label: {
                            HStack(spacing: 12) {
                                Cover(song: next).frame(width: 46, height: 46).sleeve(6)
                                VStack(alignment: .leading, spacing: 1) { Text(next.title).font(.system(size: 16)); Text(next.artist).font(.system(size: 13)).opacity(0.65) }.lineLimit(1)
                                Spacer(minLength: 0)
                                Text(next.length).font(.system(size: 13)).monospacedDigit().opacity(0.65)
                            }
                            .frame(height: 56).contentShape(.rect)
                        }
                        .buttonStyle(PressStyle())
                    }
                    if player.index + 1 >= player.queue.count { Text(player.repeats == .all ? "Starts again from the top" : "This is the last song").font(.system(size: 15)).opacity(0.65).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8) }
                }
            }
            .scrollIndicators(.never)
            .mask { LinearGradient(stops: [.init(color: .black, location: 0.88), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
        }
        .padding(.top, 8)
    }

    private var step: Int { Player.Repeats.allCases.firstIndex(of: player.repeats) ?? 0 }

    private func pill(_ name: String, _ icon: String, on: Bool, act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(on ? .black : .white).frame(maxWidth: .infinity).frame(height: 36).background(.white.opacity(on ? 0.85 : 0.16), in: .capsule).contentShape(.capsule) }
            .buttonStyle(PressStyle()).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }

    private var controls: some View {
        VStack(spacing: 0) {
            Timeline().padding(.bottom, 12)
            HStack {
                transport("Previous", "backward.fill", 30) { player.previous() }
                transport(player.playing ? "Pause" : "Play", player.playing ? "pause.fill" : "play.fill", 44) { player.toggle() }
                transport("Next", "forward.fill", 30) { player.next() }
            }
            .padding(.bottom, 16)
            HStack(spacing: 12) {
                Image(systemName: "speaker.fill")
                Volume().frame(height: 28)
                Image(systemName: "speaker.wave.3.fill")
            }
            .font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)).padding(.bottom, 12)
            HStack {
                AirPlay().frame(width: 44, height: 44).frame(maxWidth: .infinity).accessibilityLabel("AirPlay")
                Button(listing ? "Hide what comes next" : "Show what comes next", systemImage: "list.bullet") { withAnimation(.smooth(duration: 0.3)) { listing.toggle() } }
                    .labelStyle(.iconOnly).font(.system(size: 19, weight: .semibold)).foregroundStyle(.white.opacity(listing ? 1 : 0.65))
                    .frame(width: 40, height: 40).background(.white.opacity(listing ? 0.2 : 0), in: .circle).frame(maxWidth: .infinity, minHeight: 44).buttonStyle(PressStyle())
            }
        }
    }

    private func transport(_ name: String, _ icon: String, _ size: CGFloat, act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: icon).font(.system(size: size)).contentTransition(.symbolEffect(.replace)).frame(maxWidth: .infinity).frame(height: 64).contentShape(.rect) }
            .buttonStyle(PressStyle()).accessibilityLabel(name)
    }
}

/// Where the song is. It thickens while it is held.
private struct Timeline: View {
    @Environment(Player.self) private var player
    @State private var held: Double?
    var body: some View {
        let shown = held.map { $0 * player.duration } ?? player.time
        VStack(spacing: 4) {
            GeometryReader { area in
                let width = area.size.width
                Capsule().fill(.white.opacity(0.25))
                    .overlay(alignment: .leading) { Rectangle().fill(.white.opacity(held == nil ? 0.75 : 1)).frame(width: width * (held ?? player.fraction)) }
                    .clipShape(.capsule).frame(height: held == nil ? 7 : 12).frame(maxHeight: .infinity).contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { held = min(max($0.location.x / width, 0), 1) }
                        .onEnded { player.seek(to: min(max($0.location.x / width, 0), 1) * player.duration); held = nil })
            }
            .frame(height: 28)
            HStack { Text(Song.clock(shown)); Spacer(); Text("-" + Song.clock(player.duration - shown)) }
                .font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.65))
        }
        .animation(.easeOut(duration: 0.15), value: held == nil)
        .accessibilityElement().accessibilityLabel("Position").accessibilityValue("\(Song.clock(shown)) of \(Song.clock(player.duration))")
        .accessibilityAdjustableAction { player.seek(to: player.time + ($0 == .increment ? 15 : -15)) }
    }
}

/// The iPhone's own volume, the same as its side buttons.
private struct Volume: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView()
        view.tintColor = .white
        return view
    }
    func updateUIView(_ view: MPVolumeView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MPVolumeView, context: Context) -> CGSize? { CGSize(width: proposal.width ?? 200, height: 28) }
}

private struct AirPlay: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor.white.withAlphaComponent(0.65)
        view.activeTintColor = .white
        return view
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
