# Jamar

A music studio for iPhone and iPad. Songs are put together from clips on tracks, as in GarageBand; the notes are drawn in a piano roll and a step sequencer in the style of FL Studio.

**[Download the development release](https://github.com/dqfc/jamar/releases/tag/development)** (iOS 18 or newer). Take `Jamar.tipa` for TrollStore, or `Jamar.ipa` for a sideloading tool that signs it, such as AltStore, SideStore or Sideloadly.

## What it does

- **Piano roll** with draw, paint, select, erase and slice tools, chords, scales, velocities, and the notes of the other tracks shining through. Tools for snapping, humanizing, chopping, strumming and legato.
- **Step sequencer** for drums, with 21 ready-made loops from the Amen break to phonk. They are ordinary notes, so every loop can be changed.
- **Pattern and song mode**: loop the open pattern alone, or play the whole song.
- **Instruments as plugins**: Jamar Synths and Drum Kits (53 CC0 sounds), all of GeneralUser GS, and your own SoundFonts (`.sf2`, `.sf3`).
- **Keyboard and drum pads** to play and record with, and audio tracks for the microphone or imported sound files.
- **Mixer** with pan, mute, solo and seven effects per track: equalizer, filter, distortion, compressor, chorus, delay and reverb.
- **Export** as MP3 (128 to 320 kbit/s) or WAV, and as a `.jamar` project with its recordings and SoundFonts inside. Imports MIDI files too.

## Finding your way around

| To | do this |
| --- | --- |
| add a clip | tap an empty place on a track, then the plus |
| open a clip | tap it twice |
| move, shorten or repeat a clip | select it, then drag it or its ends |
| add a note | tap; drag its end for its length, tap it twice to delete it |
| select notes | hold still for a moment, then drag a frame |
| scroll and zoom | drag next to the notes; pinch sideways or up and down |
| change the instrument | tap the selected track |
| more for a track | hold the track: effects, name, colour, order |
| set the end of a pattern | drag the green handle in the ruler |

## Building

The website at [dqfc.github.io/jamar](https://dqfc.github.io/jamar/) is the `gh-pages` branch.

Open `Jamar.xcodeproj` with Xcode 26 and run it. To build without a Mac, push: the [workflow](.github/workflows/build.yml) tests on Linux first, and only uses a Mac when the app itself has changed and all checks pass. Then it replaces the development release.

Most of the app can be worked on without a Mac:

```sh
swift test --package-path JamarKit --parallel     # engine, files, MIDI, export
tools/linux-check/run.sh some-folder              # compiles and tries the app, draws its views as SVG
```

| Folder | Contents |
| --- | --- |
| `Jamar/` | the app: `Views` (SwiftUI and UIKit), `Model` (state, undo, audio session, storage), `Resources` |
| `JamarKit/` | everything else, for iOS and Linux: `CEngine` (sound engine, C++), `CLame` (MP3 encoder), `JamarCore` (song model, files, export) |
| `tools/` | the sound library's scripts and the checks for Linux |

To take a sound out of the library, delete its line in `tools/sounds.json`, then run `python3 tools/fetch_sounds.py <folder>` and `python3 tools/build_sounds.py <folder>`.

A `.jamar` file is a ZIP archive with `project.json`, `audio/` and `soundfonts/`.

## Sounds and libraries

- The synths and drum machines are recordings from [Freesound](https://freesound.org) under CC0. [Each one and its maker](docs/SOUND_CREDITS.md)
- [GeneralUser GS](https://schristiancollins.com/generaluser.php) by S. Christian Collins, under [its own license](docs/GeneralUser-GS-LICENSE.txt)
- [LAME](https://lame.sourceforge.io) 3.100, under the [LGPL](docs/LAME-COPYING.txt)
- [TinySoundFont](https://github.com/schellingb/TinySoundFont) by Bernhard Schelling, MIT, changed so that it can run on the audio thread; stb_vorbis by Sean Barrett, public domain
- The sound scripts come from [LavenderTracker](https://github.com/dqfc/lavendertracker), MIT
