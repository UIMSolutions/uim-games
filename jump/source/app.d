module app;

import std.datetime.systime : Clock;
import std.file : exists, readText, write;
import std.json : JSONType, JSONValue, parseJSON;
import std.string : format;

import vibe.stream.operations : readAllUTF8;
import vibe.vibe;

private enum string host = "127.0.0.1";
private enum ushort port = 8080;
private enum string replayFile = "recordings.json";

void main() {
    auto settings = new HTTPServerSettings;
    settings.bindAddresses = [host];
    settings.port = port;

    listenHTTP(settings, &handleRequest);

    logInfo("Jump-and-run server running on http://%s:%s", host, port);
    runApplication();
}

void handleRequest(HTTPServerRequest req, HTTPServerResponse res) {
  auto path = req.requestPath.toString();

  if (path == "/") {
        serveIndex(res);
        return;
    }

  if (path == "/api/replays") {
        if (req.method == HTTPMethod.GET) {
            listReplays(res);
            return;
        }

        if (req.method == HTTPMethod.POST) {
            saveReplay(req, res);
            return;
        }

        writeError(res, 405, "Method not allowed");
        return;
    }

    writeError(res, 404, "Not found");
}

void serveIndex(HTTPServerResponse res) {
    res.contentType = "text/html; charset=utf-8";
    res.writeBody(indexHtml);
}

void listReplays(HTTPServerResponse res) {
    auto replays = loadReplays();

    JSONValue payload;
    payload["items"] = replays;
    payload["count"] = cast(int) replays.length;

    writeJson(res, payload);
}

void saveReplay(HTTPServerRequest req, HTTPServerResponse res) {
    try {
        auto body = req.bodyReader.readAllUTF8();
        if (body.length == 0) {
            writeError(res, 400, "Body is empty");
            return;
        }

        auto replay = parseJSON(body);
        if (replay.type != JSONType.object) {
            writeError(res, 400, "Replay must be a JSON object");
            return;
        }

        if (!("events" in replay.object) || replay["events"].type != JSONType.array) {
            writeError(res, 400, "Replay must contain an events array");
            return;
        }

        replay["id"] = format("%s", Clock.currTime.stdTime);
        replay["recordedAt"] = Clock.currTime.toISOExtString();

        if (!("name" in replay.object) || replay["name"].type != JSONType.string || replay["name"].str.length == 0) {
            replay["name"] = "Player";
        }

        auto replays = loadReplays();
        replays ~= replay;

        if (replays.length > 80) {
            replays = replays[$ - 80 .. $];
        }

        saveReplays(replays);

        JSONValue payload;
        payload["ok"] = true;
        payload["saved"] = replay;
        writeJson(res, payload);
    } catch (Exception ex) {
        writeError(res, 400, format("Invalid request: %s", ex.msg));
    }
}

JSONValue[] loadReplays() {
    if (!exists(replayFile)) {
        return [];
    }

    try {
        auto data = readText(replayFile);
        if (data.length == 0) {
            return [];
        }

        auto root = parseJSON(data);
        if (root.type != JSONType.array) {
            return [];
        }

        return root.array.dup;
    } catch (Exception) {
        return [];
    }
}

void saveReplays(JSONValue[] replays) {
    JSONValue root;
    root.array = replays;
    write(replayFile, root.toString());
}

void writeJson(HTTPServerResponse res, JSONValue payload) {
    res.contentType = "application/json; charset=utf-8";
    res.writeBody(payload.toString());
}

void writeError(HTTPServerResponse res, int statusCode, string message) {
    res.statusCode = statusCode;

    JSONValue payload;
    payload["ok"] = false;
    payload["error"] = message;

    writeJson(res, payload);
}

private enum string indexHtml = q"EOS
<!doctype html>
<html lang=\"en\">
<head>
  <meta charset=\"utf-8\" />
  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1\" />
  <title>Jump-and-Run Recorder</title>
  <style>
    :root {
      color-scheme: dark;
      font-family: system-ui, sans-serif;
    }

    body {
      margin: 0;
      background: #0f172a;
      color: #e2e8f0;
      display: flex;
      flex-direction: column;
      min-height: 100vh;
    }

    .toolbar {
      padding: 12px;
      display: flex;
      gap: 8px;
      flex-wrap: wrap;
      align-items: center;
      background: #111827;
      border-bottom: 1px solid #374151;
    }

    button, input, select {
      background: #1f2937;
      color: #e5e7eb;
      border: 1px solid #4b5563;
      border-radius: 6px;
      padding: 8px 10px;
    }

    button:hover { border-color: #93c5fd; }

    #status { margin-left: auto; font-size: 14px; opacity: 0.9; }

    .game-wrap {
      display: flex;
      justify-content: center;
      padding: 16px;
    }

    canvas {
      width: min(100%, 980px);
      height: auto;
      border: 1px solid #334155;
      background: linear-gradient(#0f172a, #1e293b);
    }

    .help {
      padding: 0 16px 16px;
      color: #cbd5e1;
      font-size: 14px;
    }
  </style>
</head>
<body>
  <div class=\"toolbar\">
    <button id=\"startRec\">Start Recording</button>
    <button id=\"stopSaveRec\">Stop & Save</button>
    <button id=\"refreshList\">Refresh Replays</button>
    <select id=\"replayList\"></select>
    <button id=\"playReplay\">Play Selected Replay</button>
    <input id=\"playerName\" placeholder=\"Player name\" value=\"Player\" />
    <div id=\"status\">Ready</div>
  </div>

  <div class=\"game-wrap\">
    <canvas id=\"game\" width=\"980\" height=\"420\"></canvas>
  </div>

  <div class=\"help\">
    Controls: Space / ArrowUp to jump • R start recording • S stop & save
  </div>

  <script>
    const canvas = document.getElementById('game');
    const ctx = canvas.getContext('2d');
    const statusEl = document.getElementById('status');
    const replayListEl = document.getElementById('replayList');
    const playerNameEl = document.getElementById('playerName');

    const startRecBtn = document.getElementById('startRec');
    const stopSaveRecBtn = document.getElementById('stopSaveRec');
    const refreshListBtn = document.getElementById('refreshList');
    const playReplayBtn = document.getElementById('playReplay');

    const levelLength = 7000;
    const gravity = 0.95;
    const jumpVelocity = -15.5;
    const moveSpeed = 4.6;

    const player = { x: 140, y: 320, w: 34, h: 44, vy: 0, onGround: false };
    const camera = { x: 0 };

    let worldX = 0;
    let score = 0;
    let alive = true;
    let won = false;
    let health = 3;
    let invulnerableUntil = 0;

    const input = { jump: false, justPressed: false };

    let isRecording = false;
    let recordStart = 0;
    let recordedEvents = [];

    let isReplayMode = false;
    let replayEvents = [];
    let replayStart = 0;
    let replayIndex = 0;

    let runStart = performance.now();

    const platforms = [
      { x: 0, y: 366, w: 820, h: 54 },
      { x: 980, y: 344, w: 320, h: 76 },
      { x: 1380, y: 290, w: 180, h: 130 },
      { x: 1690, y: 336, w: 280, h: 84 },
      { x: 2060, y: 246, w: 220, h: 174 },
      { x: 2360, y: 332, w: 220, h: 88 },
      { x: 2680, y: 276, w: 180, h: 144 },
      { x: 2920, y: 200, w: 160, h: 220 },
      { x: 3210, y: 348, w: 430, h: 72 },
      { x: 3740, y: 304, w: 260, h: 116 },
      { x: 4110, y: 244, w: 220, h: 176 },
      { x: 4440, y: 192, w: 180, h: 228 },
      { x: 4700, y: 344, w: 340, h: 76 },
      { x: 5150, y: 298, w: 200, h: 122 },
      { x: 5440, y: 242, w: 220, h: 178 },
      { x: 5770, y: 330, w: 450, h: 90 },
      { x: 6330, y: 286, w: 280, h: 134 },
      { x: 6710, y: 338, w: 450, h: 82 }
    ];

    const stars = [
      { x: 1220, y: 296, taken: false },
      { x: 1450, y: 244, taken: false },
      { x: 2120, y: 200, taken: false },
      { x: 2740, y: 228, taken: false },
      { x: 2970, y: 154, taken: false },
      { x: 3840, y: 260, taken: false },
      { x: 4180, y: 198, taken: false },
      { x: 4510, y: 142, taken: false },
      { x: 5500, y: 190, taken: false },
      { x: 6400, y: 238, taken: false }
    ];

    const enemies = [
      { baseX: 1120, y: 316, w: 30, h: 28, range: 72, speed: 2.4, phase: 0.4 },
      { baseX: 1770, y: 306, w: 30, h: 30, range: 88, speed: 2.1, phase: 1.3 },
      { baseX: 2440, y: 302, w: 30, h: 30, range: 76, speed: 2.8, phase: 2.2 },
      { baseX: 3280, y: 318, w: 30, h: 30, range: 110, speed: 2.0, phase: 0.9 },
      { baseX: 3920, y: 274, w: 32, h: 30, range: 92, speed: 2.6, phase: 2.7 },
      { baseX: 4790, y: 314, w: 30, h: 30, range: 84, speed: 2.3, phase: 1.8 },
      { baseX: 5870, y: 300, w: 30, h: 30, range: 96, speed: 2.2, phase: 2.9 },
      { baseX: 6760, y: 308, w: 30, h: 30, range: 104, speed: 2.5, phase: 0.2 }
    ];

    function getEnemyRect(enemy, nowMs) {
      const enemyX = enemy.baseX + Math.sin(nowMs * 0.001 * enemy.speed + enemy.phase) * enemy.range;
      return { x: enemyX - camera.x, y: enemy.y, w: enemy.w, h: enemy.h };
    }

    function setStatus(text) { statusEl.textContent = text; }

    function resetRun() {
      player.x = 140;
      player.y = 320;
      player.vy = 0;
      player.onGround = false;
      camera.x = 0;
      worldX = 0;
      score = 0;
      alive = true;
      won = false;
      health = 3;
      invulnerableUntil = 0;
      runStart = performance.now();

      for (const star of stars) star.taken = false;

      input.jump = false;
      input.justPressed = false;

      if (!isReplayMode) {
        replayEvents = [];
        replayIndex = 0;
      }
    }

    function intersects(a, b) {
      return a.x < b.x + b.w && a.x + a.w > b.x && a.y < b.y + b.h && a.y + a.h > b.y;
    }

    function recordInput(action, isDown) {
      if (!isRecording || !alive || won) return;
      recordedEvents.push({ t: Math.floor(performance.now() - recordStart), action, isDown });
    }

    function applyReplayInputs() {
      if (!isReplayMode) return;
      const elapsed = Math.floor(performance.now() - replayStart);

      while (replayIndex < replayEvents.length && replayEvents[replayIndex].t <= elapsed) {
        const ev = replayEvents[replayIndex++];
        if (ev.action === 'jump') {
          if (ev.isDown) {
            input.jump = true;
            input.justPressed = true;
          } else {
            input.jump = false;
          }
        }
      }

      if (replayIndex >= replayEvents.length && (won || !alive)) {
        isReplayMode = false;
        setStatus('Replay finished');
      }
    }

    function update() {
      if (!alive || won) return;

      const nowMs = performance.now();

      applyReplayInputs();

      worldX += moveSpeed;
      camera.x = Math.max(0, worldX - 200);

      if (input.justPressed && player.onGround) {
        player.vy = jumpVelocity;
        player.onGround = false;
      }
      input.justPressed = false;

      player.vy += gravity;
      player.y += player.vy;

      const oldBottom = player.y + player.h - player.vy;
      player.onGround = false;

      for (const p of platforms) {
        const rect = { x: p.x - camera.x, y: p.y, w: p.w, h: p.h };
        if (intersects(player, rect)) {
          const fallingDown = player.vy >= 0;
          const wasAbove = oldBottom <= rect.y + 2;
          if (fallingDown && wasAbove) {
            player.y = rect.y - player.h;
            player.vy = 0;
            player.onGround = true;
          }
        }
      }

      for (const star of stars) {
        if (star.taken) continue;
        const rect = { x: star.x - camera.x, y: star.y, w: 16, h: 16 };
        if (intersects(player, rect)) {
          star.taken = true;
          score += 100;
        }
      }

      for (const enemy of enemies) {
        const enemyRect = getEnemyRect(enemy, nowMs);
        if (intersects(player, enemyRect)) {
          if (nowMs >= invulnerableUntil) {
            health -= 1;
            invulnerableUntil = nowMs + 1000;
            player.vy = jumpVelocity * 0.45;
            player.onGround = false;

            if (health <= 0) {
              alive = false;
              setStatus('You were defeated by enemies. Press Start Recording or Play Replay to run again.');
            } else {
              setStatus(`Hit by enemy! Health: ${health}`);
            }
          }
          break;
        }
      }

      score = Math.max(score, Math.floor(worldX / 10) * 2 + stars.filter(s => s.taken).length * 100);

      if (player.y > canvas.height + 80) {
        alive = false;
        setStatus('You fell. Press Start Recording or Play Replay to run again.');
      }

      if (worldX >= levelLength) {
        won = true;
        setStatus('You reached the goal!');
      }
    }

    function draw() {
      ctx.clearRect(0, 0, canvas.width, canvas.height);

      ctx.fillStyle = '#0b1220';
      ctx.fillRect(0, 0, canvas.width, canvas.height);

      ctx.fillStyle = '#1f2937';
      ctx.fillRect(0, 390, canvas.width, 30);

      for (const p of platforms) {
        const x = p.x - camera.x;
        if (x + p.w < 0 || x > canvas.width) continue;
        ctx.fillStyle = '#334155';
        ctx.fillRect(x, p.y, p.w, p.h);
      }

      for (const star of stars) {
        if (star.taken) continue;
        const x = star.x - camera.x;
        if (x + 16 < 0 || x > canvas.width) continue;
        ctx.fillStyle = '#facc15';
        ctx.fillRect(x, star.y, 16, 16);
      }

      for (const enemy of enemies) {
        const rect = getEnemyRect(enemy, performance.now());
        if (rect.x + rect.w < 0 || rect.x > canvas.width) continue;
        const flashing = performance.now() < invulnerableUntil;
        ctx.fillStyle = flashing ? '#fb7185' : '#ef4444';
        ctx.fillRect(rect.x, rect.y, rect.w, rect.h);
      }

      const finishX = levelLength - camera.x;
      if (finishX > -40 && finishX < canvas.width + 40) {
        ctx.fillStyle = '#22c55e';
        ctx.fillRect(finishX, 120, 12, 270);
      }

      ctx.fillStyle = alive ? '#60a5fa' : '#ef4444';
      ctx.fillRect(player.x, player.y, player.w, player.h);

      ctx.fillStyle = '#cbd5e1';
      ctx.font = '18px sans-serif';
      const mode = isReplayMode ? 'REPLAY' : (isRecording ? 'RECORDING' : 'PLAY');
      ctx.fillText(`Mode: ${mode}   HP: ${Math.max(health, 0)}   Score: ${score}   Distance: ${Math.floor(worldX)} / ${levelLength}`, 16, 28);
    }

    function tick() {
      update();
      draw();
      requestAnimationFrame(tick);
    }

    async function refreshReplayList() {
      replayListEl.innerHTML = '';
      try {
        const response = await fetch('/api/replays');
        const payload = await response.json();
        const items = payload.items || [];

        if (!items.length) {
          const option = document.createElement('option');
          option.textContent = 'No saved replays';
          option.value = '';
          replayListEl.appendChild(option);
          return;
        }

        for (const item of items) {
          const option = document.createElement('option');
          option.value = item.id;
          const playerName = item.name || 'Player';
          const itemScore = item.score || 0;
          const itemDuration = item.durationMs || 0;
          option.textContent = `${playerName} | score ${itemScore} | ${itemDuration} ms`;
          option.dataset.replay = JSON.stringify(item);
          replayListEl.appendChild(option);
        }
      } catch (error) {
        setStatus('Failed to load replays');
      }
    }

    function startRecording() {
      isReplayMode = false;
      replayEvents = [];
      replayIndex = 0;

      resetRun();

      isRecording = true;
      recordStart = performance.now();
      recordedEvents = [];
      setStatus('Recording started');
    }

    async function stopAndSaveRecording() {
      if (!isRecording) {
        setStatus('Recording is not active');
        return;
      }

      isRecording = false;

      const durationMs = Math.floor(performance.now() - recordStart);
      const payload = {
        name: playerNameEl.value || 'Player',
        score,
        durationMs,
        events: recordedEvents
      };

      try {
        const response = await fetch('/api/replays', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(payload)
        });

        const result = await response.json();
        if (!response.ok || !result.ok) {
          setStatus(result.error || 'Save failed');
          return;
        }

        setStatus(`Saved recording (${recordedEvents.length} events)`);
        await refreshReplayList();
      } catch {
        setStatus('Failed to save replay');
      }
    }

    function playSelectedReplay() {
      const selected = replayListEl.selectedOptions[0];
      if (!selected || !selected.dataset.replay) {
        setStatus('Select a replay first');
        return;
      }

      const replay = JSON.parse(selected.dataset.replay);
      const events = Array.isArray(replay.events) ? replay.events : [];
      if (!events.length) {
        setStatus('Replay has no events');
        return;
      }

      isRecording = false;
      isReplayMode = true;
      replayEvents = events;
      replayIndex = 0;
      replayStart = performance.now();

      resetRun();
      replayStart = performance.now();
      setStatus(`Playing replay: ${replay.name || 'Player'}`);
    }

    window.addEventListener('keydown', (event) => {
      const isJumpKey = event.code === 'Space' || event.code === 'ArrowUp';
      if (isJumpKey) {
        if (!input.jump) {
          input.justPressed = true;
          recordInput('jump', true);
        }
        input.jump = true;
        event.preventDefault();
      }

      if (event.code === 'KeyR') {
        startRecording();
      } else if (event.code === 'KeyS') {
        stopAndSaveRecording();
      }
    });

    window.addEventListener('keyup', (event) => {
      const isJumpKey = event.code === 'Space' || event.code === 'ArrowUp';
      if (isJumpKey) {
        input.jump = false;
        recordInput('jump', false);
        event.preventDefault();
      }
    });

    startRecBtn.addEventListener('click', startRecording);
    stopSaveRecBtn.addEventListener('click', stopAndSaveRecording);
    refreshListBtn.addEventListener('click', refreshReplayList);
    playReplayBtn.addEventListener('click', playSelectedReplay);

    resetRun();
    refreshReplayList();
    tick();
  </script>
</body>
</html>
EOS";
