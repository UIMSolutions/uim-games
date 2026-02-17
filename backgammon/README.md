# Piano Keyboard (D + GTK-D)

A simple piano keyboard application written in D using GTK-D.

## Features

- Clickable on-screen keyboard (C4 to C5)
- Computer keyboard mapping for live playing
- Audio note playback (WAV synthesis + `aplay`)
- Record note sequences with timing
- Playback and clear recorded sequences

## Keyboard controls

- Notes: `A W S E D F T G Y H U J K`
- `R`: start recording
- `X`: stop recording
- `P`: play recording
- `C`: clear recording

## Build and run

```bash
dub run
```

From the project directory:

```bash
cd backgammon
dub run
```

## Linux audio dependency

This app uses `aplay` (ALSA utils) for audio playback.

Install on Debian/Ubuntu:

```bash
sudo apt install alsa-utils
```
