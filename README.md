# BeatMate: Tuner & Metronome

Chromatic tuner, reference-tone generator, and sample-accurate
metronome in one app. English / Japanese, in-app language switch,
fully offline, no account, no ads, no subscription.

Built as app #8 of the neglected-iOS-app improvement plan, fixing
the concrete complaints against Tunable – Tuner & Metronome
(last updated 2021-08-22): sound breaking after switching apps,
tone latency, too-quiet metronome, high-frequency noise hijacking
pitch detection, missing sound-back, English-only UI.
Spec: `~/workspace/research_notes/app-clone-candidates/beatmate-spec.md`

## Features

Free:
- Chromatic tuner: note name, cent needle gauge (±50 cents),
  frequency readout, flat/sharp guidance
- A4 calibration 415–466 Hz, transposition display (C / B♭ / E♭ / F)
- "Hear reference tone" (sound-back) from the tuner screen
- Reference-tone generator, octaves 2–6, follows A4 calibration
- Metronome: BPM 30–300, tap tempo, time signatures, first-beat
  accent, volume, visual beat synced to the click timeline

Pro ($7.99 one-time, `com.beatmate.pro.unlock`):
- Instrument presets with string-by-string targets
  (guitar standard / drop D, bass, ukulele, violin)
- Metronome subdivisions (eighths, triplets, sixteenths)
- Pitch history graph for long-tone practice

## Audio design

- Pitch detection: YIN as a pure function
  (`PitchDetector.estimate(samples:sampleRate:)`) on 8,192-sample
  windows from an AVAudioEngine input tap; search range
  30–2,000 Hz, RMS + confidence gates, median smoothing.
- Metronome: pre-rendered click buffers scheduled ahead on the
  player node's sample timeline (`AVAudioTime(sampleTime:)`);
  a refill timer only tops up the schedule, so clicks cannot
  drift or jitter.
- Session: `.playAndRecord` + `.measurement` + `.defaultToSpeaker`.
  Engines rebuild on interruptions, route changes, and
  configuration changes.
- Microphone audio is processed on-device only, never recorded
  or uploaded. Metronome and tones work without mic permission.

## Build

No Mac required: Codemagic (`codemagic.yaml`) builds for the iOS
Simulator unsigned. The provisional app icon is stored as base64
in `ci/` and restored during CI (binary assets cannot ride the
GitHub snapshot push).

Pitch accuracy, latency, and metronome timing need real-device
verification; the simulator has no real microphone behavior.
