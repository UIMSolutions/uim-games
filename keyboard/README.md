# Piano Keyboard (D + GTK-D)

A piano keyboard application written in D using GTK-D.

## Features

- Clickable keys from C4 to C5
- Keyboard-to-note mapping for live playing
- Recording of note sequence with timing
- Playback of recorded sequence

## Keyboard shortcuts

- Notes: `A W S E D F T G Y H U J K`
- `R`: start recording
- `X`: stop recording
- `P`: play recording
- `C`: clear recording

## Build and run

```bash
cd keyboard
dub run
```

## Linux audio dependency

This app plays generated WAV samples using `aplay` (ALSA utils).

```bash
sudo apt install alsa-utils
```
