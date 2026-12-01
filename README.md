# NTS Status Bar Player

A small macOS menu bar player for NTS Radio, designed after Dieter Rams.

![NTS Status Bar Player playing NTS 1, the NTS 1 schedule, and the mixtape dial with the pointer over it](docs/tuner.png)

The dial has the sixteen Infinite Mixtapes on it, and NTS 1 and NTS 2 sit in the list underneath with what's on now and what's on next. Point at the dial and the dots turn into each mixtape's icon. The middle of the dial shows the show that's on, where it's broadcasting from and when it finishes, straight from NTS's live schedule. The key in the top right turns the dial into the schedule for the next day or so. It follows the system's light or dark appearance.

If you work at NTS and want to use any of this, please do. The code is MIT licensed, so you can take it, change it and ship it without asking.

## Install

1. Download the zip from [Releases](https://github.com/joeparkerrees/nts/releases/latest), unzip it and drag NTS Status Bar Player to Applications.
2. Open it. macOS says it can't check the app for malware, because it isn't notarised. Click Done.
3. Open System Settings, go to Privacy & Security, scroll down and click Open Anyway next to NTS Status Bar Player, then confirm.

You only have to do this once. It needs macOS 14 or later, and runs on Apple silicon and Intel Macs.

## Controls

- Drag the bead, click a dot or scroll over the dial to pick a mixtape. On a Force Touch trackpad you feel a tick at each one.
- The arrow keys step through the mixtapes.
- Space, or clicking the middle of the dial, plays or stops.
- Clicking NTS 1 or NTS 2 in the list plays it, and clicking again stops it.
- The key in the top right swaps the dial for the schedule of NTS 1 or NTS 2, and 1 and 2 in the top left corner switch between them. The cross or Escape goes back to the dial.
- The key in the top left shares what's on: the episode's page on nts.live, or the mixtape's page.
- Media keys work, and whatever's playing shows up in Now Playing, with the show's artwork on NTS 1 and 2.
- The AirPlay button at the end of the volume slider sends the radio to a speaker or TV. Only the player's sound goes, so the rest of the Mac keeps playing where it was. The button turns red while it's playing somewhere else.
- When another app starts making sound, the player turns itself down until it stops. System alert sounds don't count. Spotify and Music stop it. Anything that was already playing when you pressed play is left alone.
- ⌘Q, or right-click anywhere in the panel, quits.

## Build

Needs macOS 14 or later, Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen generate
xcodebuild -project Tuner.xcodeproj -scheme Tuner -configuration Release -derivedDataPath build build
open "build/Build/Products/Release/NTS Status Bar Player.app"
```

For a release that runs on Intel Macs too, add `ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO` to the `xcodebuild` line, then zip the app with `ditto -c -k --keepParent`.

It's signed ad hoc and not notarised, which is why the install steps need Open Anyway. Notarising it needs a Developer ID from the paid Apple Developer Program.

## How it works

### The API

The NTS website gets its data from a few JSON endpoints that anyone can call without a key.

- `https://www.nts.live/api/v2/live` returns both live channels, each with the show that's on now and the next seventeen, as `next` and `next2` to `next17`. `broadcast_title` is often in capitals, so the player uses `embeds.details.name`, which keeps the show's own casing. Only the current and next show have details. For the rest, `embeds` comes back as an empty array instead of an object, so the decoder in `NTS.swift` accepts either, and words in the title that are all capitals get an initial capital instead, apart from abbreviations like DJ and B2B.
- `https://www.nts.live/api/v2/mixtapes` lists the Infinite Mixtapes with their descriptions, icons and stream URLs. The list in `Station.swift` and the icons in the asset catalog came from here.

The player refreshes the schedule once a minute, or four seconds after the current show is due to end if that's sooner.

### Streams

Every channel is available two ways. The Icecast stream (`https://stream-relay-geo.ntslive.net/stream` for NTS 1, which redirects to Radiomast) is one long HTTP response, so a player can start as soon as a little audio arrives. The HLS stream the NTS website plays (`https://streams.radiomast.io/nts1/hls.m3u8`) is a playlist of short audio files.

I recorded both at the same time for 110 seconds and lined the recordings up. The HLS feed was 40.9 seconds behind on NTS 1 and 38.1 seconds behind on Poolside, so the player uses Icecast and is about 40 seconds closer to live than the website.

AVPlayer took about 3.4 seconds to make a sound on the Icecast streams with its default buffering. Setting `preferredForwardBufferDuration` to 1 second for the start got that to about 0.7 seconds, and `Radio.swift` sets it back to the default once the audio is playing so a bad connection is less likely to cut out.

### Other apps

macOS doesn't tell a Mac app when another app starts playing, the way iOS does with audio interruptions. Since macOS 14.2, Core Audio lists every process using audio and whether its output is running, which a sandboxed app can read without asking for permission. It doesn't say how loud anything is, though, and output keeps running after the sound stops. A 0.1 second system sound kept it running for 2.8 seconds, AVPlayer for 7 seconds after pausing, and Chromium, which Slack, Discord and Chrome are built on, for about 10 seconds after a 0.3 second ding.

So `OtherAudio.swift` only reports when another app's output came on, and `Radio.swift` turns the volume down to a fifth while it's on. It used to stop after 12 seconds, just longer than Chromium's 10, but a browser tab can hold its output open for longer without making a sound you'd notice, and the radio stopped for nothing. Spotify and Music post a notification when they start playing, so those two still stop it. Core Audio also never sends a change notification for the "output running" property itself, so each process gets one listener for any change, and the watcher rereads the list when one fires.

## Files

- `Station.swift` has the station list and stream URLs, in dial order.
- `NTS.swift` decodes the live schedule.
- `Radio.swift` handles playback, reconnecting, media keys, Now Playing, the schedule refresh and giving way to other apps.
- `OtherAudio.swift` notices other apps starting to make sound.
- `Dial.swift` is the mixtape dial. `Panel.swift` is everything around it.
- `MenuBarIcon.swift` draws the dial again at menu bar size, or the channel number while NTS 1 or 2 is on.
- `Theme.swift` has the colours, sizes and animation curves.

## Development

Debug builds take two flags. `--snapshot <folder>` renders the panel offscreen with today's real schedule and quits, without opening any windows. The app is sandboxed, so the folder needs to be inside its container:

```sh
"build/Build/Products/Debug/NTS Status Bar Player.app/Contents/MacOS/NTS Status Bar Player" --snapshot ~/Library/Containers/com.joeparkerrees.tuner/Data/tmp/snap
```

`--selftest` plays NTS 1 muted, retunes through a few stations and quits, printing the state after each step. It's the quickest way to check playback and the Now Playing callbacks after a change. It uses its own settings, so it won't touch your volume or station.

## Credits

- The code is MIT licensed, see [LICENSE](LICENSE).
- NTS Radio, the station names, the mixtape descriptions and the mixtape icons in `Tuner/Assets.xcassets` belong to NTS. The streams and schedule come from NTS's own public endpoints. NTS Status Bar Player is an independent project and isn't affiliated with NTS.
- The Discord logo is from [Simple Icons](https://simpleicons.org) (CC0). Discord and its logo are trademarks of Discord Inc.
- The accent red was sampled from a button on Dieter Rams's T 1000 radio for Braun.
- Thanks to [NTS Dial](https://github.com/sennabecool/nts-dial) by sennabecool, which got me started, and the [Atonemo NTS Radio Player](https://shop.nts.live/products/atonemo-nts-radio-player).
