import CoreAudio
import Foundation

/// Tells Radio when other apps start making sound, so it can get out of the way.
///
/// Core Audio lists every process using audio and whether its output is
/// running (macOS 14.2 and later), but not how loud it is. A 0.3 second Slack
/// ding keeps Chromium's output running for about 10 seconds, which looks the
/// same as the start of a YouTube video. So this only reports since when
/// another app has had its output on, and Radio decides what to do about it.
///
/// Spotify and Music announce when they start playing, so those two are
/// passed on straight away.
@MainActor
final class OtherAudio {
    /// When the earliest app that started while watching turned its output
    /// on, or nil once they've all gone quiet. Apps already playing when
    /// watching starts are left alone until they stop and start again.
    var outputChanged: (Date?) -> Void = { _ in }
    /// Spotify or Music started playing.
    var playerStarted: () -> Void = {}

    private var watching = false
    private var running: [AudioObjectID: Bool] = [:]
    private var since: [AudioObjectID: Date] = [:]
    private var reported: Date?
    private var listeners: [AudioObjectID: (address: AudioObjectPropertyAddress, block: AudioObjectPropertyListenerBlock)] = [:]
    private var playerObservers: [NSObjectProtocol] = []

    /// VoiceOver talks over everything, and the radio dipping each time would
    /// make Tuner unusable with it. Alert sounds are short and often come in
    /// bursts, so dipping for each one makes the radio pump.
    private static let ignoredBundles: Set<String> = ["com.apple.VoiceOver", "systemsoundserverd"]

    init() {
        playerObservers = Self.observePlayers(for: self)
    }

    /// Starts watching from now, treating whatever's already playing as background.
    func start() {
        stop()
        watching = true
        guard #available(macOS 14.2, *) else { return }
        listen(to: AudioObjectID(kAudioObjectSystemObject), for: Self.address(kAudioHardwarePropertyProcessObjectList))
        sync(marking: false)
    }

    func stop() {
        watching = false
        for (object, listener) in listeners {
            var address = listener.address
            AudioObjectRemovePropertyListenerBlock(object, &address, .main, listener.block)
        }
        listeners.removeAll()
        running.removeAll()
        since.removeAll()
        reported = nil
    }

    private func playerDidStart() {
        if watching { playerStarted() }
    }

    /// Rereads every process's output state. Core Audio only says something
    /// changed, not what, and there are rarely more than a few dozen processes.
    private func sync(marking: Bool = true) {
        guard watching, #available(macOS 14.2, *) else { return }
        let now = Date()
        var seen: Set<AudioObjectID> = []
        for object in Self.processObjects() where !Self.isIgnored(object) {
            seen.insert(object)
            if listeners[object] == nil { listen(to: object, for: Self.anyChange) }
            let on = Self.isRunningOutput(object)
            if on, marking, running[object] != true { since[object] = now }
            if !on { since[object] = nil }
            running[object] = on
        }
        for object in running.keys where !seen.contains(object) {
            running[object] = nil
            since[object] = nil
            listeners[object] = nil
        }
        let earliest = since.values.min()
        guard earliest != reported else { return }
        reported = earliest
        outputChanged(earliest)
    }

    private func listen(to object: AudioObjectID, for address: AudioObjectPropertyAddress) {
        let block = Self.listener(for: self)
        var address = address
        guard AudioObjectAddPropertyListenerBlock(object, &address, .main, block) == noErr else { return }
        listeners[object] = (address, block)
    }

    // MARK: Core Audio

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    /// Core Audio never announces a change to a process's "output running"
    /// property, but it does announce "running" and the process's devices
    /// changing alongside it, so a process gets one listener for everything.
    private static let anyChange = AudioObjectPropertyAddress(
        mSelector: kAudioObjectPropertySelectorWildcard,
        mScope: kAudioObjectPropertyScopeWildcard,
        mElement: kAudioObjectPropertyElementWildcard
    )

    @available(macOS 14.2, *)
    private static func processObjects() -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = Self.address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return [] }
        return objects
    }

    @available(macOS 14.2, *)
    private static func isRunningOutput(_ object: AudioObjectID) -> Bool {
        var address = Self.address(kAudioProcessPropertyIsRunningOutput)
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &running) == noErr && running != 0
    }

    @available(macOS 14.2, *)
    private static func isIgnored(_ object: AudioObjectID) -> Bool {
        var address = Self.address(kAudioProcessPropertyPID)
        var pid: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        AudioObjectGetPropertyData(object, &address, 0, nil, &size, &pid)
        if pid == ProcessInfo.processInfo.processIdentifier { return true }

        address = Self.address(kAudioProcessPropertyBundleID)
        var bundle: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &bundle) == noErr,
              let bundle = bundle?.takeRetainedValue() as String? else { return false }
        return ignoredBundles.contains(bundle)
    }

    // MARK: Callbacks from other queues
    //
    // Built outside the main actor for the same reason as Radio's: Swift 6
    // would otherwise tie them to the main thread and trap.

    nonisolated private static func listener(for watcher: OtherAudio) -> AudioObjectPropertyListenerBlock {
        { [weak watcher] _, _ in
            Task { @MainActor in watcher?.sync() }
        }
    }

    nonisolated private static func observePlayers(for watcher: OtherAudio) -> [NSObjectProtocol] {
        ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"].map { name in
            DistributedNotificationCenter.default().addObserver(forName: .init(name), object: nil, queue: .main) { [weak watcher] note in
                guard note.userInfo?["Player State"] as? String == "Playing" else { return }
                Task { @MainActor in watcher?.playerDidStart() }
            }
        }
    }
}
