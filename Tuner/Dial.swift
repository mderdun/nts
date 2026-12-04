import AppKit
import SwiftUI

/// The mixtape dial. A white disc with each Infinite Mixtape as a dot in a
/// ring, like the dot index on a Braun clock, and a black bead that rides the ring to whichever one is dialled.
/// Point at the dial and the dots turn into NTS's mixtape icons, with the
/// bead carrying the dialled one. While a live channel is on there's no
/// bead, since no mixtape is playing. Drag
/// or click the ring to tune, click the middle to play or stop.
struct Dial: View {
    let radio: Radio
    var size: CGFloat
    /// Holds the icons open without a pointer, for snapshots.
    var showsIcons: Bool
    /// A station to show in the middle from outside the dial, like a hovered channel key.
    var previewing: Int?
    /// Whether this dial may play the one-time sweep. Off for snapshots.
    var playsIntro: Bool

    @State private var beadAngle: Double
    @State private var pointerInside = false
    /// A dial position under the pointer.
    @State private var hovered: Int?
    @State private var grab: Grab?
    @State private var pressingCenter = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("dialIntroShown") private var introShown = false

    private enum Grab { case ring, center }

    init(radio: Radio, size: CGFloat = Theme.panelWidth - Theme.gutter * 2, showsIcons: Bool = false, previewing: Int? = nil, playsIntro: Bool = false) {
        self.radio = radio
        self.size = size
        self.showsIcons = showsIcons
        self.previewing = previewing
        self.playsIntro = playsIntro
        _beadAngle = State(initialValue: Double(radio.dialPosition) * 360 / Double(radio.mixtapes.count))
    }

    private var radius: CGFloat { size / 2 }
    /// Where the dots sit. There's no drawn ring, the dots make the circle.
    private var ringRadius: CGFloat { radius - 17.5 }
    /// Anything closer to the middle than this is the play/stop button.
    private var centerRadius: CGFloat { ringRadius - 26 }
    private var count: Int { radio.mixtapes.count }
    private var step: Double { 360 / Double(count) }
    private var revealed: Bool { showsIcons || pointerInside || grab == .ring }
    /// True while NTS 1 or 2 is tuned, so the dial is set but not playing.
    private var dialIsIdle: Bool { radio.station.channel != nil }
    /// The station shown in the middle: a hovered mixtape, a hovered key, or nothing.
    private var highlighted: Int? { hovered.map { radio.mixtapes[$0] } ?? previewing }

    /// Icons arrive on ease-out-quint and leave faster, all at once. With
    /// Reduce Motion they only fade.
    private var revealAnimation: Animation {
        guard revealed else { return Theme.leave }
        return reduceMotion ? .easeOut(duration: 0.15) : Theme.arrive
    }

    var body: some View {
        ZStack {
            Circle().fill(Theme.paper)

            ForEach(0..<count, id: \.self) { position in
                mark(position)
            }

            bead

            Readout(radio: radio, previewing: highlighted.map { radio.stations[$0] }, dialSize: size)
                .frame(width: centerRadius * 2 - 20)
        }
        .frame(width: size, height: size)
        .scaleEffect(pressingCenter && !reduceMotion ? 0.985 : 1)
        .animation(pressingCenter ? Theme.keyDown : Theme.keyUp, value: pressingCenter)
        .contentShape(Circle())
        .gesture(drag)
        .onAppear(perform: sweepOnce)
        .onContinuousHover { phase in
            switch phase {
            case .active(let point):
                pointerInside = true
                let distance = distanceFromCenter(point)
                hovered = distance > centerRadius && distance <= radius ? position(at: point) : nil
            case .ended:
                pointerInside = false
                hovered = nil
            }
        }
        .onChange(of: radio.dialPosition) { old, new in
            let turn = shortestTurn(from: old, to: new) * step
            // Keys and scroll notches already move the dial in your hand, so
            // the bead lands on the detent instead of travelling behind them.
            if radio.lastTuneWasStep || reduceMotion {
                var instant = Transaction()
                instant.disablesAnimations = true
                withTransaction(instant) { beadAngle += turn }
            } else {
                withAnimation(Theme.detent) { beadAngle += turn }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mixtape dial")
        .accessibilityValue(radio.stations[radio.dialed].name)
        .accessibilityAdjustableAction { direction in
            radio.step(direction == .increment ? 1 : -1)
        }
        .accessibilityAction(named: radio.isOn ? "Stop" : "Play") { radio.toggle() }
    }

    /// A dot at rest, the mixtape's icon while you're pointing at the dial.
    /// Icons stay upright as they go round, like the numbers on a clock.
    private func mark(_ position: Int) -> some View {
        let station = radio.stations[radio.mixtapes[position]]
        let isDialed = position == radio.dialPosition
        let isHovered = highlighted == radio.mixtapes[position] && !(isDialed && !dialIsIdle)
        let angle = Double(position) * step * .pi / 180
        // The icons ripple out from the bead as they appear, 8ms a step, and
        // all leave together.
        let distance = abs(shortestTurn(from: radio.dialPosition, to: position))
        let delay = revealed && !reduceMotion ? distance * 0.008 : 0
        let hiddenScale: CGFloat = reduceMotion ? 1 : 0.6

        return ZStack {
            Circle()
                .fill(Theme.faint)
                .frame(width: 3, height: 3)
                .opacity(revealed ? 0 : 1)
            StationIcon(station: station)
                .frame(width: 18, height: 18)
                .foregroundStyle(isHovered ? Theme.ink : Theme.muted)
                .scaleEffect(revealed ? (isHovered && !reduceMotion ? 1.12 : 1) : hiddenScale)
                .opacity(revealed ? 1 : 0)
        }
        // The bead covers whichever mixtape is dialled. With NTS 1 or 2 on
        // there's no bead, so every mark shows.
        .opacity(isDialed && !dialIsIdle ? 0 : 1)
        .animation(.easeOut(duration: 0.2), value: dialIsIdle)
        .position(x: radius + ringRadius * sin(angle), y: radius - ringRadius * cos(angle))
        .animation(revealAnimation.delay(delay), value: revealed)
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .animation(radio.lastTuneWasStep ? nil : .easeOut(duration: 0.15), value: radio.dialPosition)
    }

    /// The bead grows from a dot into a disc carrying the dialled mixtape's
    /// icon. While NTS 1 or 2 is on there's no bead: no mixtape is playing,
    /// so the dial shows nothing as picked. The icon is counter-rotated so it
    /// stays upright while the bead travels.
    private var bead: some View {
        let icon = StationIcon(station: radio.stations[radio.dialed])
            .frame(width: 15, height: 15)
            .id(radio.dialed)
            .transition(.scale(scale: 0.5).combined(with: .opacity))
            .rotationEffect(.degrees(-beadAngle))

        return ZStack {
            // Drawn at full size and scaled, so it can only grow evenly
            // from its centre. Animating the frame let the icon inside
            // set the circle's size instead.
            Circle()
                .fill(Theme.ink)
                .frame(width: 30, height: 30)
                .overlay {
                    icon
                        .foregroundStyle(Theme.paper)
                        .opacity(revealed ? 1 : 0)
                }
                .scaleEffect(revealed || reduceMotion ? 1 : 7 / 30)
                // Reduce Motion swaps the dot and the disc instead of growing one.
                .opacity(reduceMotion && !revealed ? 0 : 1)
                .overlay {
                    if reduceMotion {
                        Circle().fill(Theme.ink).frame(width: 7, height: 7).opacity(revealed ? 0 : 1)
                    }
                }
        }
        .opacity(dialIsIdle ? 0 : 1)
        .scaleEffect(dialIsIdle && !reduceMotion ? 0.5 : 1)
        .animation(revealAnimation, value: revealed)
        .animation(.easeOut(duration: 0.2), value: dialIsIdle)
        .offset(y: -ringRadius)
        .rotationEffect(.degrees(beadAngle))
    }

    /// The first time the dial ever opens, the bead goes once round the ring
    /// and lands back where it was, so it's clear the dial turns. Never again
    /// after that, and not at all with Reduce Motion. Grabbing the dial
    /// mid-sweep just retargets the bead from wherever it's got to.
    private func sweepOnce() {
        guard playsIntro, !introShown else { return }
        introShown = true
        guard !reduceMotion else { return }
        withAnimation(Theme.sweep.delay(0.4)) { beadAngle += 360 }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if grab == nil {
                    grab = distanceFromCenter(value.startLocation) < centerRadius ? .center : .ring
                }
                switch grab {
                case .ring:
                    // Ignore the dead zone at the very middle where angle is noise.
                    guard distanceFromCenter(value.location) > 12 else { return }
                    let target = radio.mixtapes[position(at: value.location)]
                    guard target != radio.tuned else { return }
                    radio.tune(to: target)
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                case .center:
                    pressingCenter = distanceFromCenter(value.location) < centerRadius
                case nil:
                    break
                }
            }
            .onEnded { value in
                if grab == .center, distanceFromCenter(value.location) < centerRadius {
                    radio.toggle()
                }
                grab = nil
                pressingCenter = false
            }
    }

    private func distanceFromCenter(_ point: CGPoint) -> CGFloat {
        hypot(point.x - radius, point.y - radius)
    }

    /// Nearest dial position to a point, clockwise from twelve o'clock.
    private func position(at point: CGPoint) -> Int {
        var degrees = atan2(point.x - radius, radius - point.y) * 180 / .pi
        if degrees < 0 { degrees += 360 }
        return Int((degrees / step).rounded()) % count
    }

    private func shortestTurn(from old: Int, to new: Int) -> Double {
        var delta = (new - old) % count
        if delta > count / 2 { delta -= count }
        if delta < -count / 2 { delta += count }
        return Double(delta)
    }
}

/// NTS's own mixtape icons, and for the live channels the numbered square
/// nts.live uses, drawn here so it stays sharp at any size.
struct StationIcon: View {
    let station: Station

    var body: some View {
        if let channel = station.channel {
            GeometryReader { geometry in
                RoundedRectangle(cornerRadius: geometry.size.width * 0.14)
                    .overlay {
                        Text(channel)
                            .font(.system(size: geometry.size.width * 0.72, weight: .semibold))
                            .blendMode(.destinationOut)
                    }
                    .compositingGroup()
            }
        } else {
            Image(station.id)
                .resizable()
                .renderingMode(.template)
                .interpolation(.high)
                .scaledToFit()
        }
    }
}

/// What's in the middle of the dial: the tuned station, or the one under the
/// pointer while you hover the ring.
private struct Readout: View {
    let radio: Radio
    let previewing: Station?
    let dialSize: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var station: Station { previewing ?? radio.station }
    private var isTunedStation: Bool { station == radio.station }
    /// A preview follows the pointer, so it swaps instantly. Only a real tune
    /// from the pointer gets the settle.
    private var swap: Animation? {
        previewing == nil && !radio.lastTuneWasStep ? Theme.settle : nil
    }

    var body: some View {
        let schedule = radio.schedule(for: station)
        let p = ReadoutPrototype.self
        let label = HStack(spacing: 5) {
            if isTunedStation, radio.state == .playing {
                Circle().fill(Theme.red).frame(width: 5, height: 5)
                    .transition(.scale.combined(with: .opacity))
            }
            Text(station.channel == nil ? "Mixtape" : station.name)
        }
        .font(.system(size: p.labelSize))
        .foregroundStyle(Theme.muted)

        let title = Text(schedule?.now.title ?? station.name)
            .font(.system(size: 15))
            .foregroundStyle(Theme.ink)
            .lineLimit(3)

        let detail = Text(detail(schedule))
            .font(.system(size: p.detailSize))
            .foregroundStyle(Theme.muted)
            .lineLimit(station.channel == nil ? 4 : 2)
            .monospacedDigit()

        Group {
            switch p.layout {
            case .centred:
                VStack(spacing: 4) { label; title; detail }
            case .pinned:
                // The label's top sits a fixed distance above the middle;
                // the title and detail flow down from it.
                VStack(spacing: 4) { label; title; detail }
                    .frame(height: dialSize, alignment: .top)
                    .padding(.top, dialSize / 2 - p.pinAbove)
                    .frame(height: dialSize, alignment: .top)
            case .slots:
                // Fixed bands, each centred in its own.
                VStack(spacing: 4) {
                    label.frame(height: Self.lineHeight(p.labelSize))
                    title.frame(height: Self.lineHeight(15) * 3)
                    detail.frame(height: Self.lineHeight(p.detailSize) * 4)
                }
            }
        }
        .multilineTextAlignment(.center)
        .id(station.id)
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 3)))
        .animation(swap, value: station.id)
        .animation(Theme.settle, value: radio.state)
    }

    private static func lineHeight(_ size: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize: size)
        return ceil(font.ascender - font.descender + font.leading)
    }

    private func detail(_ schedule: Schedule?) -> String {
        if isTunedStation, radio.state == .failed {
            return "Couldn’t connect. Click to try again."
        }
        guard station.channel != nil else { return station.blurb }
        guard let now = schedule?.now else { return "Live" }
        let until = "Until \(now.end.formatted(date: .omitted, time: .shortened))"
        return [now.location, until].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Prototype switches for the readout's layout and type sizes, so the
/// snapshot can render each variant. Defaults are the shipping layout.
@MainActor
enum ReadoutPrototype {
    enum Layout: String, CaseIterable { case centred, pinned, slots }
    static var layout: Layout = .centred
    static var labelSize: CGFloat = 11
    static var detailSize: CGFloat = 12
    /// For the pinned layout: how far above the middle the label's top sits.
    static var pinAbove: CGFloat = 50
}
