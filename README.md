<p align="center">
  <img src="Sources/HapticApp/Resources/VixiLogo.png" alt="VIXI Logo" width="110" />
</p>

<h1 align="center">VIXI</h1>

<p align="center">
  Native macOS menu bar app that speaks text, plays tones, and performs melodies through your MacBook's Force Touch trackpad — no speakers used.
</p>

---

## Features

- **Haptic Speech** — Synthesizes macOS voices silently in memory (`AVSpeechSynthesizer`) and drives the trackpad motor via 10 ms LPC formant and pitch analysis.
- **Tones** — Custom frequency (`100–4,000 Hz`), duration, intensity, live waveform visualization, and 10 built-in presets.
- **Music** — Piano-roll note composer (`C5–C7` + rests), tempo (`60–200 BPM`), looping, and 5 original preset melodies.
- **Hardware Safety Engine** — Strict motor intensity limiting (`<= 100%`), continuous playback protection, automatic cooldown, emergency stop, hardware health locking, and local usage statistics.
- **Native macOS UI** — Liquid Glass notch-anchored Compact Pill & Expanded Workspace, plus a modern sidebar Settings window.

## Requirements

- MacBook with Force Touch trackpad (2015+) or Magic Trackpad 2+
- macOS 13+ (Apple Silicon & Intel universal build)

## Build & Run

```sh
# Run test suite (26 tests)
swift run HapticTestRunner

# Build universal VIXI.app (local ad-hoc)
./scripts/build-app.sh
open build/VIXI.app

# Package DMG (dist/VIXI.dmg)
./scripts/create-dmg.sh
```

For public distribution (Developer ID signing + Apple notarization):

```sh
./scripts/create-dmg.sh release
```

## Notes

- Inspired by [NO SPEAKER](https://github.com/os6/nospeaker).
- Uses Apple's private `MultitouchSupport` framework (`dlopen`/`dlsym`); future macOS updates may affect compatibility.
- Place your MacBook on a hard surface and keep hands off the trackpad for the clearest sound.

## License

MIT — see [LICENSE](LICENSE).
