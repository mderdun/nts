import AppKit
import AVKit
import SwiftUI

/// Everything that drops out of the menu bar.
struct Panel: View {
    @Bindable var radio: Radio
    /// Snapshots only: shows the dial's icons without a pointer over it.
    var showsIcons: Bool
    /// Snapshots turn this off so rendering never uses up the one-time sweep.
    var playsIntro: Bool
    @FocusState private var focused: Bool
    @State private var scroll = ScrollTuner()
    @State private var swipe = ScheduleSwipe()
    /// A live channel row under the pointer, previewed in the middle of the dial.
    @State private var previewing: Int?
    /// The dial's place shows the schedule instead.
    @State private var showsSchedule: Bool
    /// Which live channel the schedule lists, "1" or "2".
    @State private var scheduleChannel = "1"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Snapshots only: opens this show in the schedule, counted from now.
    var expandsShow: Int?

    init(radio: Radio, showsIcons: Bool = false, playsIntro: Bool = true, showsSchedule: Bool = false, expandsShow: Int? = nil) {
        self.radio = radio
        self.expandsShow = expandsShow
        self.showsIcons = showsIcons
        self.playsIntro = playsIntro
        _showsSchedule = State(initialValue: showsSchedule)
        _scheduleChannel = State(initialValue: radio.station.channel ?? "1")
    }

    private var faceSize: CGFloat { Theme.panelWidth - Theme.gutter * 2 }
    /// The corner keys out beside the disc, 20pt down from the panel's top,
    /// with their glyphs' ink on the content edges like everything below.
    /// Share's ink starts 6.5pt into its target and the list's ends 6pt
    /// short of its target's edge.
    private static let shareKey = EdgeInsets(top: -4, leading: -6.5, bottom: 0, trailing: 0)
    private static let listKey = EdgeInsets(top: -4, leading: 0, bottom: 0, trailing: -6)
    /// The schedule's 1, 2 and cross sit in a row above the card, outside it,
    /// on the corner keys' line so the list turns into the cross without
    /// dropping. The red disc and the cross's ink land on the card's edges.
    private static let headerKey = EdgeInsets(top: -4, leading: 0, bottom: 0, trailing: -7.5)
    private static let headerSwitch = EdgeInsets(top: -4, leading: -3, bottom: 0, trailing: 0)
    /// The header row's bottom, 20pt down, plus an 8pt gap to the card.
    private static let cardTop: CGFloat = 28
    /// Opening and closing the schedule: the disc squaring off, the key's
    /// step into the card and the list turning into a cross all move as one,
    /// on one bounce-free spring that can reverse mid-way. Closing is a fifth
    /// quicker, since you've already decided.
    private static let opening = Animation.spring(duration: 0.3, bounce: 0)
    private static let closing = Animation.spring(duration: 0.24, bounce: 0)

    var body: some View {
        VStack(spacing: Theme.gutter) {
            // The schedule sits under the dial, so the dial's white disc
            // fading out over it reads as the disc squaring off into a card.
            ZStack(alignment: .topTrailing) {
                if showsSchedule {
                    ScheduleCard(radio: radio, channel: $scheduleChannel, expandsShow: expandsShow)
                        .transition(.modifier(
                            active: Squaring(radius: faceSize / 2, reveal: 0, top: 0),
                            identity: Squaring(radius: Theme.cardRadius, reveal: 1, top: Self.cardTop)
                        ))
                    ChannelSwitch(radio: radio, channel: $scheduleChannel)
                        .padding(Self.headerSwitch)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .transition(.opacity)
                        // Drawn after the list, but read before it: 1, 2, Close, then the shows.
                        .accessibilitySortPriority(2)
                }
                Dial(radio: radio, showsIcons: showsIcons, previewing: previewing, playsIntro: playsIntro)
                    .opacity(showsSchedule ? 0 : 1)
                    .allowsHitTesting(!showsSchedule)
                    .accessibilityHidden(showsSchedule)
                // Out in the corners over the dial. Over the schedule the list
                // key turns into a cross on the header row above the card,
                // level with 1 and 2. Share has nothing to do there.
                ShareKey(radio: radio)
                    .padding(Self.shareKey)
                    .opacity(showsSchedule ? 0 : 1)
                    .disabled(showsSchedule)
                    .allowsHitTesting(!showsSchedule)
                    .accessibilityHidden(showsSchedule)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                ScheduleKey(open: showsSchedule) { toggleSchedule() }
                    .padding(showsSchedule ? Self.headerKey : Self.listKey)
                    .accessibilitySortPriority(showsSchedule ? 1 : 0)
            }
            .frame(width: faceSize, height: faceSize)
            Transport(radio: radio)
            Channels(radio: radio, previewing: $previewing)
            Footer()
        }
        .padding(Theme.gutter)
        .frame(width: Theme.panelWidth)
        .background(Theme.ground)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(keys: [.leftArrow, .upArrow]) { _ in
            radio.step(-1)
            return .handled
        }
        .onKeyPress(keys: [.rightArrow, .downArrow]) { _ in
            radio.step(1)
            return .handled
        }
        .onKeyPress(.space) {
            radio.toggle()
            return .handled
        }
        .onKeyPress(.escape) {
            guard showsSchedule else { return .ignored }
            toggleSchedule(animated: false)
            return .handled
        }
        .onKeyPress(characters: ["q"]) { press in
            guard press.modifiers.contains(.command) else { return .ignored }
            NSApp.terminate(nil)
            return .handled
        }
        .contextMenu {
            Button("Quit NTS Status Bar Player") { NSApp.terminate(nil) }
        }
        .onAppear {
            focused = true
            scroll.install(radio)
            scroll.paused = showsSchedule
            swipe.active = showsSchedule
            swipe.install { direction in
                // Fingers left turns to the next channel, right to the first.
                let target = direction == .left ? "2" : "1"
                guard target != scheduleChannel else { return }
                scheduleChannel = target
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            // A napping app's timers can run late, so catch up before the
            // panel draws rather than after the network answers.
            radio.catchUpClock()
            Task { await radio.refresh() }
        }
        .onDisappear {
            scroll.remove()
            swipe.remove()
        }
        // Scrolling the schedule mustn't turn the dial behind it, and a
        // sideways swipe only flips channels while the schedule is up.
        .onChange(of: showsSchedule) { _, open in
            scroll.paused = open
            swipe.active = open
        }
    }

    /// A click gets the morph. Escape and Reduce Motion swap at once, since
    /// a keyboard action shouldn't wait on an animation.
    private func toggleSchedule(animated: Bool = true) {
        if !showsSchedule, let channel = radio.station.channel { scheduleChannel = channel }
        guard animated, !reduceMotion else {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { showsSchedule.toggle() }
            return
        }
        withAnimation(showsSchedule ? Self.closing : Self.opening) { showsSchedule.toggle() }
    }
}

/// Two-finger scroll or a mouse wheel turns the dial, one detent per notch.
@MainActor
private final class ScrollTuner {
    private var monitor: Any?
    private var travel: CGFloat = 0
    private let detent: CGFloat = 18
    /// While the schedule is up, scrolling scrolls it.
    var paused = false

    func install(_ radio: Radio) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event, radio) }
            return event
        }
    }

    func remove() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(_ event: NSEvent, _ radio: Radio) {
        // Momentum would spin you past where your fingers stopped.
        guard !paused, event.momentumPhase.isEmpty else { return }
        if event.phase == .began { travel = 0 }

        let delta = abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) ? event.scrollingDeltaY : -event.scrollingDeltaX
        guard delta != 0 else { return }

        guard event.hasPreciseScrollingDeltas else {
            radio.step(delta > 0 ? -1 : 1)
            return
        }
        travel += delta
        while abs(travel) >= detent {
            let direction: CGFloat = travel > 0 ? 1 : -1
            radio.step(direction > 0 ? -1 : 1)
            travel -= direction * detent
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }
}

/// A sideways two-finger swipe over the panel flips the schedule between
/// NTS 1 and NTS 2. Vertical scrolling still scrolls the list.
@MainActor
private final class ScheduleSwipe {
    private var monitor: Any?
    private var tracker = SwipeTracker()
    var active = false

    func install(_ onSwipe: @escaping (SwipeTracker.Direction) -> Void) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event, onSwipe) }
            return event
        }
    }

    func remove() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(_ event: NSEvent, _ onSwipe: (SwipeTracker.Direction) -> Void) {
        // Trackpad gestures only, and never the coast after the fingers lift.
        guard active, event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty else { return }
        let phase: SwipeTracker.Phase
        if event.phase.contains(.began) {
            phase = .began
        } else if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            phase = .ended
        } else if event.phase.contains(.changed) {
            phase = .changed
        } else {
            return
        }
        // With natural scrolling the deltas already follow the fingers.
        let toFingers: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        if let direction = tracker.track(phase, dx: event.scrollingDeltaX * toFingers, dy: event.scrollingDeltaY * toFingers) {
            onSwipe(direction)
        }
    }
}

// MARK: Transport

private struct Transport: View {
    @Bindable var radio: Radio

    var body: some View {
        HStack(spacing: 14) {
            PlayButton(radio: radio)
            VolumeSlider(value: $radio.volume)
            AirPlayButton(player: radio.player)
        }
    }
}

/// Sends the radio to an AirPlay speaker or TV. Only Tuner's player moves,
/// so the rest of the Mac keeps playing where it was.
private struct AirPlayButton: View {
    let player: AVPlayer
    @State private var hovering = false

    var body: some View {
        RoutePicker(player: player, hovering: hovering)
            .frame(width: 20, height: 20)
            .onHover { hovering = $0 }
            // The glyph is 14pt wide in a 20pt target. Letting the target
            // overhang lands the ink on the row's right edge, the way the
            // play key sits on its left, and keeps the 14pt gap to the slider.
            .padding(.horizontal, -3)
            .help("Play on another speaker")
    }
}

/// Apple's route picker, recoloured: grey like the Discord logo at rest, ink
/// under the pointer, and red while the sound's going to another device.
private struct RoutePicker: NSViewRepresentable {
    let player: AVPlayer
    let hovering: Bool

    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.player = player
        picker.isRoutePickerButtonBordered = false
        picker.setRoutePickerButtonColor(NSColor(Theme.ink), for: .normalHighlighted)
        picker.setRoutePickerButtonColor(NSColor(Theme.red), for: .active)
        picker.setRoutePickerButtonColor(NSColor(Theme.red), for: .activeHighlighted)
        return picker
    }

    func updateNSView(_ picker: AVRoutePickerView, context: Context) {
        picker.setRoutePickerButtonColor(NSColor(hovering ? Theme.ink : Theme.muted), for: .normal)
    }
}

private struct PlayButton: View {
    let radio: Radio
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // No extra haptic here: a trackpad click is already a click.
        Button(action: radio.toggle) {
            ZStack {
                Circle().fill(Theme.ink)
                // Filled and stroked with round joins, so the corners come out soft.
                TransportGlyph(stop: radio.isOn ? 1 : 0)
                    .fill(Theme.paper)
                    .overlay {
                        TransportGlyph(stop: radio.isOn ? 1 : 0)
                            .stroke(Theme.paper, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                    }
                    .animation(reduceMotion ? .easeOut(duration: 0.12) : .snappy(duration: 0.24), value: radio.isOn)
            }
            .frame(width: 34, height: 34)
            .background {
                LoadingRing(active: radio.state == .loading)
                    .frame(width: 44, height: 44)
            }
        }
        .buttonStyle(PlayKey(reduceMotion: reduceMotion))
        .help(radio.isOn ? "Stop" : "Play")
        .accessibilityLabel(radio.isOn ? "Stop" : "Play")
    }
}

/// A channel row: lit under the pointer and a step darker while it's held,
/// so the click lands before the stream does. It goes down at once and
/// lets go on the hover fade.
private struct RowKey: ButtonStyle {
    let hovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let state: Theme.RowState = pressed ? .pressed : hovering ? .hovered : .resting
        return configuration.label
            .environment(\.rowState, state)
            .background(state == .resting ? .clear : Theme.rowBackground(state))
            .animation(pressed ? nil : .easeOut(duration: 0.12), value: pressed)
    }
}

/// A Braun key: goes down quickly and comes straight back up, no wobble.
/// With Reduce Motion it dims instead of moving.
private struct PlayKey: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        return configuration.label
            .scaleEffect(pressed && !reduceMotion ? 0.96 : 1)
            .opacity(pressed && reduceMotion ? 0.7 : 1)
            .animation(pressed ? Theme.keyDown : Theme.keyUp, value: pressed)
    }
}

/// Play and stop as one shape. The triangle's tip is two points sitting on
/// top of each other, and they split into the square's right-hand corners,
/// so pressing play folds the triangle into stop.
private struct TransportGlyph: Shape {
    /// 0 is play, 1 is stop.
    var stop: Double

    var animatableData: Double {
        get { stop }
        set { stop = newValue }
    }

    func path(in rect: CGRect) -> Path {
        // Inset by the stroke so the rounded outline lands on these sizes.
        // The triangle sits right of centre because its visual weight is on the left.
        let play = CGRect(x: rect.midX - 3.4, y: rect.midY - 5, width: 8.6, height: 10)
        let square = CGRect(x: rect.midX - 4, y: rect.midY - 4, width: 8, height: 8)
        let playPoints = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0.5), CGPoint(x: 1, y: 0.5), CGPoint(x: 0, y: 1)]
        let stopPoints = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]

        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * stop }
        let box = CGRect(
            x: mix(play.minX, square.minX), y: mix(play.minY, square.minY),
            width: mix(play.width, square.width), height: mix(play.height, square.height)
        )
        let points = zip(playPoints, stopPoints).map { from, to in
            CGPoint(x: box.minX + mix(from.x, to.x) * box.width, y: box.minY + mix(from.y, to.y) * box.height)
        }

        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        return path
    }
}

/// A thin arc that goes round the button while a stream connects.
private struct LoadingRing: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // With Reduce Motion the arc holds still; the ring appearing is the signal.
        TimelineView(.animation(paused: !active || reduceMotion)) { context in
            let turn = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9
            ZStack {
                Circle().stroke(Theme.line, lineWidth: 1.5)
                Circle()
                    .trim(from: 0, to: 0.22)
                    .stroke(Theme.ink, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(.degrees(turn * 360))
            }
        }
        .opacity(active ? 1 : 0)
        .scaleEffect(active ? 1 : 0.85)
        .animation(.easeOut(duration: 0.2), value: active)
    }
}

private struct VolumeSlider: View {
    @Binding var value: Double
    private let knob: CGFloat = 14

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width - knob
            let x = width * value
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.line).frame(height: 2)
                Capsule().fill(Theme.ink).frame(width: x + knob / 2, height: 2)
                Circle()
                    .fill(Theme.paper)
                    .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
                    .frame(width: knob, height: knob)
                    .offset(x: x)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                value = min(1, max(0, (drag.location.x - knob / 2) / width))
            })
        }
        .frame(height: 32)
        .accessibilityElement()
        .accessibilityLabel("Volume")
        .accessibilityValue("\(Int(value * 100)) percent")
        .accessibilityAdjustableAction { direction in
            value = min(1, max(0, value + (direction == .increment ? 0.1 : -0.1)))
        }
    }
}

// MARK: Live channels

/// Both live channels at a glance, so you can see what's on without tuning.
private struct Channels: View {
    let radio: Radio
    @Binding var previewing: Int?

    var body: some View {
        let live = radio.stations.indices.filter { radio.stations[$0].channel != nil }
        VStack(spacing: 0) {
            ForEach(Array(live.enumerated()), id: \.element) { position, index in
                if position > 0 {
                    Rectangle().fill(Theme.ground).frame(height: 1).padding(.leading, 48)
                }
                ChannelRow(radio: radio, index: index, previewing: $previewing)
            }
        }
        .background(Theme.paper)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
    }
}

private struct ChannelRow: View {
    let radio: Radio
    let index: Int
    @Binding var previewing: Int?
    @State private var hovering = false

    /// How far the top of the title's capitals sits below the top of its
    /// line, so the badge's top edge can line up with them.
    private static let capTop: CGFloat = {
        let font = NSFont.systemFont(ofSize: 13)
        return font.ascender - font.capHeight
    }()

    private var station: Station { radio.stations[index] }
    private var isRed: Bool { station.channel == "1" }
    private var isOn: Bool { radio.tuned == index && radio.isOn }
    private var isPlaying: Bool { radio.tuned == index && radio.state == .playing }

    var body: some View {
        let schedule = radio.schedule(for: station)
        Button {
            isOn ? radio.stop() : radio.play(index)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                // Red for 1 and white for 2, like the coloured keys on a Braun set.
                Text(station.channel ?? "")
                    .font(.system(size: 13, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(isRed ? Theme.onRed : Theme.ink)
                    .frame(width: 26, height: 26)
                    .background {
                        Circle().fill(isRed ? Theme.red : Theme.paper)
                        if !isRed { Circle().strokeBorder(Theme.line, lineWidth: 1) }
                    }
                    .padding(.top, Self.capTop)

                VStack(alignment: .leading, spacing: 2) {
                    // Crossfades when the show changes on the hour.
                    Text(schedule?.now.title ?? station.name)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.ink)
                        .contentTransition(.opacity)
                        .animation(.easeOut(duration: 0.15), value: schedule?.now.title)
                    if let next = schedule?.next {
                        HStack(spacing: 6) {
                            Text(next.start.formatted(date: .omitted, time: .shortened))
                                .monospacedDigit()
                            Text(next.title)
                        }
                        .font(.system(size: 11))
                        .rowMutedText()
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 12)
            .padding(.trailing, 24)
            .padding(.vertical, 10)
            .overlay(alignment: .topTrailing) {
                // Lights up once sound is coming out of this channel. While it
                // connects, the ring round the play key is the only signal.
                Circle()
                    .fill(Theme.red)
                    .frame(width: 5, height: 5)
                    .opacity(isPlaying ? 1 : 0)
                    .padding(.top, 12)
                    .padding(.trailing, 12)
                    .animation(.easeOut(duration: 0.15), value: isPlaying)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(RowKey(hovering: hovering))
        .onHover { inside in
            hovering = inside
            if inside { previewing = index } else if previewing == index { previewing = nil }
        }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityLabel("\(station.name), \(schedule?.now.title ?? "live")")
        .accessibilityValue(isOn ? "Playing" : "")
    }
}

// MARK: Share

/// Top left of the panel: shares what's on. A live channel's show links to
/// its episode page, a mixtape to its own page.
///
/// It opens a plain menu rather than the system share tray. The tray is
/// drawn by another process and starts up again every time it opens, which
/// takes long enough to feel broken. A menu opens at once.
private struct ShareKey: View {
    let radio: Radio
    @State private var hovering = false
    @State private var anchor = MenuAnchor()

    var body: some View {
        let station = radio.station
        let show = radio.schedule(for: station)?.now
        let title = show?.title ?? station.name
        let page = show?.page ?? station.page
        Button {
            anchor.popUp(ShareMenu.make(page, title: title))
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(hovering ? Theme.ink : Theme.muted)
                // The glyph's arrow makes it sit high; this centres its box.
                .offset(y: -1)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
                .background(AnchorView(anchor: anchor))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help("Share what’s on")
        .accessibilityLabel("Share \(title)")
    }
}

/// Copy Link, then every way macOS can share a link, the same list as the
/// tray's.
@MainActor
enum ShareMenu {
    static func make(_ page: URL, title: String) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(ActionItem("Copy Link", image: NSImage(systemSymbolName: "link", accessibilityDescription: nil)) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([page as NSURL])
        })
        menu.addItem(.separator())
        for service in services(for: page) {
            let image = service.image.copy() as? NSImage
            image?.size = NSSize(width: 16, height: 16)
            menu.addItem(ActionItem(service.menuItemTitle, image: image) {
                service.subject = title
                service.perform(withItems: [page])
            })
        }
        return menu
    }

    /// Deprecated in favour of the share tray, which is what's too slow here.
    /// The first call takes about 200ms and later ones about 15ms. Making it
    /// at launch instead would load the sharing frameworks, about 20 MB, for
    /// everyone who never shares.
    private static func services(for page: URL) -> [NSSharingService] {
        NSSharingService.sharingServices(forItems: [page])
    }
}

/// A menu item that runs a closure.
private final class ActionItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, image: NSImage?, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
        self.image = image
    }

    required init(coder: NSCoder) {
        fatalError("Not built from a nib.")
    }

    @objc private func run() { handler() }
}

/// Holds the share key's AppKit view, so its menu can drop down from under it.
@MainActor
private final class MenuAnchor {
    weak var view: NSView?

    func popUp(_ menu: NSMenu) {
        guard let view else { return }
        // The view isn't flipped, so just below its bottom edge is y = -4.
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: view)
    }
}

private struct AnchorView: NSViewRepresentable {
    let anchor: MenuAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        anchor.view = view
    }
}

// MARK: Schedule

/// Top right of the panel: swaps the dial for the schedule and back.
private struct ScheduleKey: View {
    let open: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            // Both glyphs are always drawn, one over the other, so the swap
            // runs the same both ways and can turn round mid-way. It rides
            // the open or close spring.
            ZStack {
                glyph("list.bullet", size: 12, shown: !open)
                glyph("xmark", size: 11, shown: open)
            }
            .foregroundStyle(hovering ? Theme.ink : Theme.muted)
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help(open ? "Close the schedule" : "See the schedule")
        .accessibilityLabel(open ? "Close schedule" : "Schedule")
    }

    /// The leaving glyph shrinks deep, fades and blurs a little as the other
    /// grows in. A timid shrink would read as a glitch rather than a swap.
    private func glyph(_ name: String, size: CGFloat, shown: Bool) -> some View {
        Image(systemName: name)
            .font(.system(size: size, weight: .medium))
            .scaleEffect(shown ? 1 : 0.3)
            .opacity(shown ? 1 : 0)
            .blur(radius: shown ? 0 : 3)
    }
}

/// How the schedule arrives: it starts as the dial's disc and squares off
/// into a card while the list fades up, its top dropping to make room for
/// the header row, and goes back the same way.
private struct Squaring: ViewModifier {
    let radius: CGFloat
    let reveal: Double
    let top: CGFloat

    func body(content: Content) -> some View {
        content
            .opacity(reveal)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.paper, in: RoundedRectangle(cornerRadius: radius))
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .padding(.top, top)
    }
}

/// The schedule's 1 and 2 keys, on the header row above its card.
private struct ChannelSwitch: View {
    let radio: Radio
    @Binding var channel: String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(radio.stations.compactMap(\.channel), id: \.self) { item in
                ChannelKey(channel: item, selected: item == channel) { channel = item }
            }
        }
    }
}

/// One live channel's day: what's on now, then everything NTS lists after
/// it. A hairline marks midnight.
private struct ScheduleCard: View {
    let radio: Radio
    @Binding var channel: String
    var expandsShow: Int?
    /// The one show opened in place, by start time.
    @State private var expanded: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let schedule = radio.stations.first { $0.channel == channel }.flatMap { radio.schedule(for: $0) }
        let shows = schedule.map { [$0.now] + $0.upcoming } ?? []

        VStack(spacing: 0) {
            if shows.isEmpty, radio.scheduleFailed {
                VStack(spacing: 6) {
                    Text("Couldn’t load the schedule.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.ink)
                    Button("Try again") { Task { await radio.refresh() } }
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if shows.isEmpty {
                // Still on its way: the first fetch hasn't come back yet.
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Loading the schedule")
            } else {
            ScrollView {
                let timeWidth = ScheduleRow.timeWidth(for: shows)
                // Rows reach the card's sides so their highlight does, like
                // the channel rows. Their 5pt top and bottom make the 10pt
                // between lines, and the list's own padding makes up the rest.
                VStack(spacing: 0) {
                    ForEach(Array(shows.enumerated()), id: \.offset) { index, show in
                        if index > 0, !Calendar.current.isDate(show.start, inSameDayAs: shows[index - 1].start) {
                            Rectangle().fill(Theme.ground).frame(height: 1)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                        }
                        ScheduleRow(show: show, timeWidth: timeWidth, expanded: expanded == show.start) {
                            withAnimation(reduceMotion ? nil : Theme.settle) {
                                expanded = expanded == show.start ? nil : show.start
                            }
                        }
                    }
                }
                .padding(.top, 7)
                .padding(.bottom, 11)
            }
            .id(channel)
            // The old list goes at once and the new one fades in, so the two
            // days never overlap mid-switch.
            .transition(.asymmetric(insertion: .opacity, removal: .identity))
            .scrollIndicators(.never)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 4)
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16)
                }
            }
            }
        }
        .animation(.easeOut(duration: 0.12), value: channel)
        // A different day's list: nothing in it is open.
        .onChange(of: channel) { expanded = nil }
        .onAppear {
            if let expandsShow, let schedule = radio.stations.first(where: { $0.channel == channel }).flatMap({ radio.schedule(for: $0) }) {
                let shows = [schedule.now] + schedule.upcoming
                if shows.indices.contains(expandsShow) { expanded = shows[expandsShow].start }
            }
        }
    }
}

/// One show in the schedule, on one line. A title too long for the line
/// scrolls to its end while the pointer rests on it. Clicking opens the row
/// in place: the whole title, where it's from, its hours and a link to the
/// episode's page, which NTS has even for shows that haven't aired yet.
private struct ScheduleRow: View {
    let show: Show
    let timeWidth: CGFloat
    let expanded: Bool
    let toggle: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let timeFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)

    /// The widest start time in the list, so the titles share one left edge.
    static func timeWidth(for shows: [Show]) -> CGFloat {
        let widths = shows.map { show in
            (time(show) as NSString).size(withAttributes: [.font: timeFont]).width
        }
        return (widths.max() ?? 0).rounded(.up)
    }

    private static func time(_ show: Show) -> String {
        show.start.formatted(date: .omitted, time: .shortened)
    }

    /// "London · 14:00–15:00", or just the hours when NTS doesn't say where.
    private var whereAndWhen: String {
        let hours = "\(Self.time(show))–\(show.end.formatted(date: .omitted, time: .shortened))"
        return [show.location, hours].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(Self.time(show))
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .rowMutedText()
                        .frame(width: timeWidth, alignment: .leading)
                    if expanded {
                        // Capped, so a run-on title can't push the list away.
                        Text(show.title)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        MarqueeText(text: show.title, scrolling: hovering && !reduceMotion)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 5)
                .padding(.bottom, expanded ? 2 : 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(Self.time(show)), \(show.title)")
            .accessibilityValue(expanded ? "Open" : "")
            .accessibilityHint(expanded ? "Closes the details" : "Shows where it’s from and a link to the episode")

            if expanded {
                VStack(alignment: .leading, spacing: 3) {
                    Text(whereAndWhen)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .rowMutedText()
                    if let page = show.page {
                        FooterLink(url: page) { linkHovering in
                            HStack(spacing: 3) {
                                Text("Episode page")
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 8, weight: .semibold))
                            }
                            .font(.system(size: 11))
                            .foregroundStyle(linkHovering ? Theme.ink : Theme.rowMuted(.hovered))
                        }
                        .accessibilityLabel("Open the episode page")
                    }
                }
                .padding(.leading, 12 + timeWidth + 10)
                .padding(.trailing, 12)
                .padding(.bottom, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity)
            }
        }
        // Open, the row keeps the hover ground so it reads as one piece.
        .environment(\.rowState, expanded || hovering ? .hovered : .resting)
        .background(expanded || hovering ? Theme.hover : .clear)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// A one-line title. While `scrolling`, a title that doesn't fit slides
/// left to show its end, waits, comes back and goes again; otherwise it's
/// cut off with an ellipsis as usual.
private struct MarqueeText: View {
    let text: String
    let scrolling: Bool
    @State private var available: CGFloat = 0
    @State private var offset: CGFloat = 0

    private static let font = NSFont.systemFont(ofSize: 13)

    private var plan: Marquee.Plan? {
        let width = ceil((text as NSString).size(withAttributes: [.font: Self.font]).width)
        return Marquee.plan(textWidth: width, available: available)
    }

    var body: some View {
        let moving = scrolling && plan != nil
        // The one-line copy sets the size and is what's measured, so the
        // moving copy drawn over it can never widen the row.
        Text(text)
            .lineLimit(1)
            .opacity(moving ? 0 : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
            .overlay(alignment: .leading) {
                if moving {
                    Text(text).fixedSize().offset(x: offset)
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(Theme.ink)
            .clipped()
            .mask {
                // Soft edges while it moves, so letters don't stop at a hard cut.
                HStack(spacing: 0) {
                    LinearGradient(colors: [moving && offset < 0 ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing).frame(width: 8)
                    Rectangle()
                    LinearGradient(colors: [.black, moving ? .clear : .black], startPoint: .leading, endPoint: .trailing).frame(width: 8)
                }
            }
            // A new title mid-hover (a name arriving) starts over with its own distance.
            .task(id: "\(moving)|\(text)") { await run(moving ? plan : nil) }
    }

    private func run(_ plan: Marquee.Plan?) async {
        guard let plan else {
            withAnimation(.easeOut(duration: 0.15)) { offset = 0 }
            return
        }
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            withAnimation(.linear(duration: plan.duration)) { offset = -plan.distance }
            try? await Task.sleep(for: .seconds(plan.duration + 1.2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.35)) { offset = 0 }
            try? await Task.sleep(for: .milliseconds(350))
        }
    }
}

/// The schedule's channel switch. The picked channel looks like its key in
/// the list below, red for 1 and white for 2. The other is just its numeral.
/// The disc is 18pt in a 24pt target, so in the card's corner its 9pt radius
/// and 3pt gap make the corner's 12pt.
private struct ChannelKey: View {
    let channel: String
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let isRed = channel == "1"
        Button(action: action) {
            Text(channel)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(selected ? (isRed ? Theme.onRed : Theme.ink) : hovering ? Theme.ink : Theme.mutedOnGround)
                .frame(width: 18, height: 18)
                .background {
                    if selected {
                        Circle().fill(isRed ? Theme.red : Theme.paper)
                        if !isRed { Circle().strokeBorder(Theme.line, lineWidth: 1) }
                    }
                }
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: selected)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityLabel("NTS \(channel)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: Footer

private struct Footer: View {
    var body: some View {
        HStack {
            FooterLink(url: URL(string: "https://www.nts.live")!) { hovering in
                Text("nts.live")
                    .foregroundStyle(hovering ? Theme.ink : Theme.mutedOnGround)
            }
            .help("Open the NTS website")
            Spacer()
            // The invite nts.live itself links to in its footer.
            FooterLink(url: URL(string: "https://discord.gg/nts-chat")!) { hovering in
                Image("discord")
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .frame(width: 14, height: 14)
                    .foregroundStyle(hovering ? Theme.ink : Theme.muted)
                    .frame(width: 20, height: 16)
            }
            .help("Join the chat")
            .accessibilityLabel("NTS on Discord")
        }
        .font(.system(size: 11))
        .padding(.horizontal, 4)
    }
}

/// Opens a page in the browser. The target reaches 8pt past the label on
/// every side but takes no extra room, since an 11pt word is a hard thing
/// to hit, and it opens through NSWorkspace so the panel can't swallow it.
private struct FooterLink<Label: View>: View {
    let url: URL
    @ViewBuilder let label: (_ hovering: Bool) -> Label
    @State private var hovering = false

    var body: some View {
        Button { NSWorkspace.shared.open(url) } label: {
            label(hovering)
                .padding(8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-8)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}
