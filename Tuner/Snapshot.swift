#if DEBUG
import AppKit
import SwiftUI

/// `Tuner --snapshot <dir>` renders the panel offscreen with today's real
/// schedule and exits, so the UI can be checked without opening anything.
@MainActor
enum Snapshot {
    static func render(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let schedules = (try? Data(contentsOf: NTS.liveURL)).flatMap { try? NTS.decode($0) } ?? [:]
        // The real episode records, fetched the slow simple way.
        let episodes = Dictionary(uniqueKeysWithValues: schedules.values.flatMap(\.nameSources).compactMap { url in
            (try? Data(contentsOf: url)).flatMap(NTS.episode(from:)).map { (url, $0) }
        })
        let poolside = Station.all.firstIndex { $0.id == "poolside" } ?? 2

        let states: [(name: String, tuned: Int, playing: Bool, icons: Bool, schedule: Bool)] = [
            ("nts1-playing", 0, true, false, false),
            ("nts1-icons", 0, true, true, false),
            ("nts1-schedule", 0, true, false, true),
            ("nts2-stopped", 1, false, false, false),
            ("nts2-schedule", 1, false, false, true),
            ("poolside-playing", poolside, true, false, false),
            ("poolside-icons", poolside, true, true, false),
        ]
        for state in states {
            for dark in [false, true] {
                let radio = Radio(defaults: UserDefaults(suiteName: "snapshot")!)
                radio.seedForSnapshot(tuned: state.tuned, playing: state.playing, schedules: schedules, episodes: episodes)
                let panel = Panel(radio: radio, showsIcons: state.icons, playsIntro: false, showsSchedule: state.schedule).fixedSize()
                guard let png = png(of: panel, dark: dark) else { continue }
                try? png.write(to: directory.appendingPathComponent("\(state.name)\(dark ? "-dark" : "").png"))
            }
        }

        // A show opened in place in the schedule, a few down the list.
        for dark in [false, true] {
            let radio = Radio(defaults: UserDefaults(suiteName: "snapshot")!)
            radio.seedForSnapshot(tuned: 0, playing: true, schedules: schedules, episodes: episodes)
            let panel = Panel(radio: radio, playsIntro: false, showsSchedule: true, expandsShow: 4).fixedSize()
            if let png = png(of: panel, dark: dark) {
                try? png.write(to: directory.appendingPathComponent("nts1-schedule-open\(dark ? "-dark" : "").png"))
            }
        }

        renderReadoutSheet(to: directory, schedules: schedules, episodes: episodes)

        // What the schedule shows when nts.live can't be reached.
        let offline = Radio(defaults: UserDefaults(suiteName: "snapshot")!)
        offline.seedForSnapshot(tuned: 0, playing: false, schedules: [:])
        if let png = png(of: Panel(radio: offline, playsIntro: false, showsSchedule: true).fixedSize()) {
            try? png.write(to: directory.appendingPathComponent("schedule-offline.png"))
        }

        let icons: [(String, String?, Bool)] = [
            ("menubar-stopped", nil, false), ("menubar-playing", nil, true),
            ("menubar-1-stopped", "1", false), ("menubar-1-playing", "1", true),
            ("menubar-2-stopped", "2", false), ("menubar-2-playing", "2", true),
        ]
        for (name, channel, playing) in icons {
            // Drawn at its real 18pt size at 2x, the menu bar's scale on a
            // Retina screen, so a blurred edge shows up here too.
            let icon = MenuBarIcon.image(position: 0, of: 16, channel: channel, playing: playing)
            guard let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 36, pixelsHigh: 36, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ) else { continue }
            bitmap.size = icon.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            icon.draw(in: NSRect(origin: .zero, size: icon.size))
            NSGraphicsContext.restoreGraphicsState()
            if let png = bitmap.representation(using: .png, properties: [:]) {
                try? png.write(to: directory.appendingPathComponent("\(name).png"))
            }
        }
    }

    /// Every station on its own dial, with a hairline through the middle,
    /// so the readout can be checked for movement from station to station.
    /// The last dial is a worst case: a three-line live title and a place.
    private static func renderReadoutSheet(to directory: URL, schedules: [String: Schedule], episodes: [URL: NTS.Episode]) {
        var worst = schedules
        if let real = schedules["1"] {
            let long = Show(
                title: "Platos Combinados w/\u{00A0}Joe Cotch &\u{00A0}Friends Live From the Lisbon Archive",
                location: "Lisbon", start: real.now.start, end: real.now.end, artwork: nil, page: nil
            )
            worst["1"] = Schedule(now: long, upcoming: real.upcoming)
        }
        let live = Station.all.indices.filter { Station.all[$0].channel != nil }
        let mixtapes = Station.all.indices.filter { Station.all[$0].channel == nil }
        let cells = (live + mixtapes).map { ($0, schedules) } + [(0, worst)]
        let sheet = LazyVGrid(columns: Array(repeating: GridItem(.fixed(256), spacing: 12), count: 5), spacing: 12) {
            ForEach(cells.indices, id: \.self) { i in
                let radio = Radio(defaults: UserDefaults(suiteName: "snapshot")!)
                let _ = radio.seedForSnapshot(tuned: cells[i].0, playing: true, schedules: cells[i].1, episodes: episodes)
                Dial(radio: radio)
                    .overlay { Rectangle().fill(Theme.red.opacity(0.35)).frame(height: 0.5) }
            }
        }
        .padding(16)
        .background(Theme.ground)
        .fixedSize()
        if let png = png(of: sheet) {
            try? png.write(to: directory.appendingPathComponent("readout-sheet.png"))
        }
    }

    /// Renders at 2x through a hosting view in a window that's never shown.
    /// ImageRenderer can't draw AppKit views, so the AirPlay button would
    /// come out as a placeholder.
    private static func png(of view: some View, dark: Bool = false) -> Data? {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        // The real panel takes the system's appearance from its window.
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.setContentSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
        let size = host.bounds.size
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return bitmap.representation(using: .png, properties: [:])
    }
}
#endif

#if DEBUG
/// `Tuner --selftest` plays NTS 1 muted, retunes through a few stations the
/// way a drag would, prints each state and quits. It runs the Now Playing
/// artwork and KVO callbacks that only fire with real streams.
@MainActor
enum SelfTest {
    static func run(_ radio: Radio) {
        radio.volume = 0
        Task {
            @MainActor func report(_ label: String) {
                print(label, radio.station.name, radio.state)
                fflush(stdout)
            }
            await radio.refresh()
            radio.play(0)
            try? await Task.sleep(for: .seconds(6))
            report("after play")
            for index in [1, 2, 3, 4, 1] {
                radio.tune(to: index)
                try? await Task.sleep(for: .milliseconds(120))
            }
            try? await Task.sleep(for: .seconds(6))
            report("after drag")
            radio.step(-1)
            try? await Task.sleep(for: .seconds(6))
            report("after step")
            radio.stop()
            report("after stop")
            exit(0)
        }
    }
}
#endif
