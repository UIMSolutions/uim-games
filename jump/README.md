# Jump-and-Run (D + vibe.d)

A browser-based jump-and-run game served by a D backend using vibe.d.

## Features

- Side-scrolling jump-and-run gameplay
- Patrolling enemies with collision damage (3 HP)
- Record key input timeline during a run
- Save recordings to server (`recordings.json`)
- Replay any saved recording

## Run

```bash
cd jump
dub run
```

Open:

- http://127.0.0.1:8080

## Controls

- `Space` or `ArrowUp`: jump
- `R`: start recording
- `S`: stop and save recording

## API

- `GET /api/replays` — list saved replays
- `POST /api/replays` — save replay payload
