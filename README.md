# Guitar Tuner

A simple guitar tuner for macOS and iOS, written in SwiftUI.

- **Any Pitch** names the note it hears and how many cents flat or sharp it is.
- **Standard** matches each sound to the closest of the six strings and shows how far off it is.
- **Alternate** does the same for 16 other tunings, including Drop D, DADGAD and Open G.

You can choose which microphone or audio interface to listen to. Audio is processed on your device and never recorded or sent anywhere.

## Install on macOS

Download the `.pkg` from the [latest release](https://github.com/anuvgupta/tuner/releases/latest) and open it. Needs macOS 14 or later.

There is no iOS release yet, but you can build it from source (iOS 17 or later).

## Build

Open `GuitarTuner.xcodeproj` in Xcode and run the `GuitarTuner` scheme. For an iPhone or iPad, first choose your team under Signing & Capabilities.

The project file is generated from `project.yml`. After changing that, or adding files, run [`xcodegen`](https://github.com/yonaskolb/XcodeGen).

Pitch detection uses the [YIN algorithm](https://en.wikipedia.org/wiki/YIN_(algorithm)), in `Sources/PitchDetector.swift`. Tunings are listed in `Sources/Music.swift`.

`tools/release.sh <version>` makes a signed, notarized macOS installer.
