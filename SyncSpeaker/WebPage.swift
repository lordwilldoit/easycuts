/// The page browser guests open.
enum WebPage {
    static let html = #"""
<!doctype html>
<html lang="en"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,viewport-fit=cover">
<meta name="theme-color" content="#140f33">
<title>SyncSpeaker</title>
<style>
:root{--pink:#ff78ab;--violet:#734df2;--card:rgba(255,255,255,.07);--muted:rgba(255,255,255,.6)}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
html,body{margin:0;min-height:100%;background:linear-gradient(#140f33,#330d2e) fixed;color:#fff;font-family:-apple-system,system-ui,Segoe UI,Roboto,sans-serif}
main{max-width:520px;margin:0 auto;padding:24px 16px 48px}
h1{font-size:34px;font-weight:900;margin:8px 0 4px;letter-spacing:-.5px}
.muted{color:var(--muted);font-size:14px}
.card{background:var(--card);border-radius:20px;padding:18px;margin-top:16px}
button{font:inherit;color:#fff;border:0;cursor:pointer}
.big{width:100%;padding:16px;border-radius:16px;font-size:17px;font-weight:700;background:linear-gradient(90deg,var(--violet),var(--pink))}
.ghost{background:var(--card);padding:10px 14px;border-radius:12px;font-weight:600}
input[type=text]{width:100%;padding:12px;border-radius:12px;border:0;background:var(--card);color:#fff;font-size:16px}
input[type=range]{width:100%;accent-color:var(--pink)}
.row{display:flex;align-items:center;gap:10px}
.between{justify-content:space-between}
.seg{display:flex;background:var(--card);border-radius:10px;padding:3px}
.seg button{flex:1;padding:8px;border-radius:8px;background:none;font-size:14px}
.seg button.on{background:rgba(255,255,255,.18)}
.emojis{display:flex;justify-content:center;gap:6px;margin-top:14px;flex-wrap:wrap}
.emojis button{width:46px;height:46px;border-radius:50%;background:rgba(255,255,255,.08);font-size:24px}
.bar{height:6px;background:rgba(255,255,255,.12);border-radius:3px;overflow:hidden;margin-top:14px}
.bar div{height:100%;width:0;background:linear-gradient(90deg,var(--violet),var(--pink))}
.times{display:flex;justify-content:space-between;font-size:12px;color:var(--muted);margin-top:4px;font-variant-numeric:tabular-nums}
#song{font-size:20px;font-weight:800;text-align:center;margin-top:12px}
#status{text-align:center}
.pulse{width:120px;height:120px;border-radius:50%;margin:8px auto 0;background:linear-gradient(90deg,var(--violet),var(--pink));display:flex;align-items:center;justify-content:center;font-size:48px;transition:transform .1s}
#yt{width:100%;aspect-ratio:16/9;border-radius:14px;overflow:hidden;background:#000;display:none;pointer-events:none}
#yt iframe{width:100%;height:100%}
.overlay{position:fixed;inset:0;display:none;align-items:center;justify-content:center;flex-direction:column;z-index:20;pointer-events:none;text-align:center;padding:24px}
#banner{background:rgba(0,0,0,.55)}
#banner .t{font-size:54px;font-weight:900;text-shadow:0 0 18px var(--pink);word-break:break-word}
#count{background:rgba(0,0,0,.6)}
#count .t{font-size:160px;font-weight:900;color:var(--pink);text-shadow:0 0 24px var(--pink)}
#light{position:fixed;inset:0;z-index:15;display:none;flex-direction:column;justify-content:flex-end;align-items:center;padding:24px 16px 40px}
#light .x{position:absolute;top:calc(env(safe-area-inset-top) + 12px);right:16px;width:44px;height:44px;border-radius:50%;background:rgba(0,0,0,.3);font-size:18px}
#lightsong{font-size:24px;font-weight:900;text-shadow:0 0 8px rgba(0,0,0,.6);text-align:center}
#reacts{position:fixed;inset:0;pointer-events:none;z-index:30;overflow:hidden}
.react{position:absolute;text-align:center;transition:transform 3s linear,opacity 3s linear}
.react .e{font-size:48px}
.react .n{font-size:11px;font-weight:700;background:rgba(0,0,0,.35);border-radius:10px;padding:2px 6px}
.hidden{display:none!important}
#game{background:rgba(0,0,0,.75);pointer-events:none}
#game .e{font-size:90px}
#game .t{font-size:48px;font-weight:900;text-shadow:0 0 20px var(--pink)}
#game .s{font-size:18px;color:rgba(255,255,255,.85);margin-top:6px}
#game.held{background:rgba(220,30,30,.8);animation:pulse .6s infinite alternate}
#game.spot{background:#fff;color:#000}
#game.spot .t{text-shadow:none;color:#000}
@keyframes pulse{from{background:rgba(220,30,30,.55)}to{background:rgba(220,30,30,.9)}}
#guess{position:fixed;inset:0;z-index:25;display:none;flex-direction:column;justify-content:center;gap:12px;padding:24px;background:rgba(0,0,0,.88)}
#guess h2{text-align:center;margin:0;font-size:28px}
#guess .c{padding:16px;border-radius:14px;background:rgba(255,255,255,.12);font-size:17px;font-weight:700}
#guess .c.on{background:linear-gradient(90deg,var(--violet),var(--pink))}
#bars{display:flex;align-items:flex-end;gap:4px;height:70px;margin-top:10px}
#bars div{flex:1;border-radius:4px;background:linear-gradient(var(--pink),var(--violet));height:4px}
#potatoBar{position:fixed;left:50%;bottom:40px;transform:translateX(-50%);z-index:21;background:rgba(0,0,0,.6);padding:12px 18px;border-radius:999px;font-weight:700;display:none;pointer-events:none}
</style></head>
<body>
<main>
  <section id="joinView">
    <div class="pulse">🔊</div>
    <h1 style="text-align:center">SyncSpeaker</h1>
    <p class="muted" style="text-align:center">Join the party from your browser. Your phone becomes one of the speakers.</p>
    <div class="card">
      <div class="muted" style="margin-bottom:6px">Your name</div>
      <input id="name" type="text" maxlength="30" autocomplete="off">
      <div style="height:14px"></div>
      <button class="big" id="joinBtn">Tap to join</button>
      <p class="muted" style="font-size:12px;margin-bottom:0">Turn your ringer on and keep this page open on screen.</p>
    </div>
  </section>

  <section id="partyView" class="hidden">
    <div class="row between">
      <div><h1>Joined</h1><div class="muted" id="conn">Connecting…</div></div>
    </div>
    <div class="card">
      <div id="yt"><div id="ytp"></div></div>
      <div id="pulse" class="hidden"></div>
      <div id="bars"></div>
      <div id="song">Waiting for the host…</div>
      <div class="muted" id="status"></div>
      <div class="bar"><div id="prog"></div></div>
      <div class="times"><span id="cur">0:00</span><span id="dur">0:00</span></div>
      <div class="emojis" id="emojiBar"></div>
    </div>
    <div class="card">
      <div class="row between"><b>This phone</b><span class="muted" id="link"></span></div>
      <div style="height:12px"></div>
      <div class="muted" style="margin-bottom:4px">Volume</div>
      <input type="range" id="vol" min="0" max="1" step="0.01" value="1">
      <div style="height:10px"></div>
      <div class="muted" style="font-size:12px;margin-bottom:10px">Tightest sync with the screen on. It keeps playing if you lock the phone, just a little looser.</div>
      <div class="row between"><span class="muted">Fine-tune timing</span><span class="muted" id="nudgeLbl">in sync</span></div>
      <input type="range" id="nudge" min="-250" max="250" step="5" value="0">
      <div class="row between" style="margin-top:10px">
        <button class="ghost" id="resync">Re-sync</button>
        <button class="ghost" id="lightBtn">Light show</button>
      </div>
    </div>
  </section>
</main>

<div id="light"><button class="x" id="lightX">✕</button><div id="lightsong"></div><div class="emojis" id="lightEmojis"></div></div>
<div class="overlay" id="banner"><div class="t"></div><div class="muted f"></div></div>
<div class="overlay" id="count"><div class="t"></div></div>
<div id="reacts"></div>
<div class="overlay" id="game"><div class="e"></div><div class="t"></div><div class="s"></div></div>
<div id="potatoBar"></div>
<div id="guess"><h2>🎵 Guess the song</h2><div class="muted" id="guessLeft" style="text-align:center"></div><div id="guessChoices" style="display:flex;flex-direction:column;gap:10px"></div><div class="muted" id="guessNote" style="text-align:center"></div></div>

<script>
"use strict";
const CLIENT_ID = Math.random().toString(36).slice(2) + Date.now().toString(36);
const $ = s => document.querySelector(s);
const EMOJIS = ["🔥","🙌","😂","❤️","🕺","💯"];

let lastSeq = -1, online = false, ctx = null, gainNode = null, panner = null, eqNodes = [], analyser = null;
let buffer = null, src = null, track = null;
// A plain <audio> element keeps playing when the phone locks (Web Audio gets frozen by Safari).
const player = new Audio();
player.preload = "auto"; player.playsInline = true; player.setAttribute("playsinline", "");
// Tiny speed nudges sound cleaner as a plain resample than as time-stretching.
if ("preservesPitch" in player) player.preservesPitch = false;
if ("webkitPreservesPitch" in player) player.webkitPreservesPitch = false;
let audioLead = 0.08, lastSeek = false, driftTimer = null, playStartTimer = null;
let diffs = [], lastSeekAt = 0, rateUntil = 0;
let state = { playing: false, at: 0, pos: 0 };
let samples = [], offset = 0, haveClock = false;
let vol = 1, master = 1, globalDb = 0, nudge = 0;
let lightOn = false, lightLocalOff = false, theme = 0;
let yt = null, ytReady = false, ytPrimed = false, ytApiLoaded = false, ytStartTimer = null, ytDrift = null, ytLead = 0.2, ytLastSeek = false;
let countdownAt = null, wakeLock = null, level = 0, avg = 0, flash = 0;
let myName = "";
let transitions = false, fadeEv = null;
let frozen = false, potato = null, potatoBoom = false, spot = null, spotTimer = null, boomTimer = null;
let guessR = null, guessChoice = null, guessRes = null, guessResTimer = null;
const fxCache = {}, shoutBufs = {};

function now() { return performance.now() / 1000; }
function hostNow() { return now() + offset; }
function fmt(t) { t = Math.max(0, Math.floor(t || 0)); return Math.floor(t / 60) + ":" + String(t % 60).padStart(2, "0"); }

// ---------- Join ----------
try { $("#name").value = localStorage.getItem("ssName") || ("Guest " + Math.floor(100 + Math.random() * 900)); }
catch (e) { $("#name").value = "Guest " + Math.floor(100 + Math.random() * 900); }

$("#joinBtn").onclick = async () => {
  myName = ($("#name").value || "Guest").trim().slice(0, 30) || "Guest";
  try { localStorage.setItem("ssName", myName); } catch (e) {}
  const AC = window.AudioContext || window.webkitAudioContext;
  ctx = new AC({ latencyHint: "playback" });
  // Unlock audio on iOS with a silent blip inside the tap.
  const blip = ctx.createBuffer(1, 1, 22050), b = ctx.createBufferSource();
  b.buffer = blip; b.connect(ctx.destination); b.start(0);
  if (ctx.resume) { try { await ctx.resume(); } catch (e) {} }
  try { player.src = silentWav(); await player.play(); player.pause(); } catch (e) {}
  buildGraph();
  try { if (navigator.wakeLock) wakeLock = await navigator.wakeLock.request("screen"); } catch (e) {}
  $("#joinView").classList.add("hidden");
  $("#partyView").classList.remove("hidden");
  buildEmojiBar();
  for (let i = 0; i < 16; i++) $("#bars").appendChild(document.createElement("div"));
  connect();
  requestAnimationFrame(frame);
};

document.addEventListener("visibilitychange", async () => {
  if (document.visibilityState === "visible") {
    try { if (navigator.wakeLock) wakeLock = await navigator.wakeLock.request("screen"); } catch (e) {}
    if (ctx && ctx.state !== "running") { try { await ctx.resume(); } catch (e) {} }
    schedule();                       // back to the precise engine
  } else if (track && track.kind === "file" && state.playing) {
    scheduleElement();                // hand off to the player iOS keeps running when locked
  }
});

function buildGraph() {
  const specs = [["lowshelf", 120], ["peaking", 1500], ["highshelf", 8000]];
  eqNodes = specs.map(([type, f]) => { const n = ctx.createBiquadFilter(); n.type = type; n.frequency.value = f; n.Q.value = 1; n.gain.value = 0; return n; });
  panner = ctx.createStereoPanner ? ctx.createStereoPanner() : null;
  gainNode = ctx.createGain();
  analyser = ctx.createAnalyser(); analyser.fftSize = 1024;
  let chain = [eqNodes[0], eqNodes[1], eqNodes[2]];
  if (panner) chain.push(panner);
  chain.push(gainNode, analyser, ctx.destination);
  for (let i = 0; i < chain.length - 1; i++) chain[i].connect(chain[i + 1]);
  applyGain();
}

function applyGain() {
  if (gainNode) gainNode.gain.value = vol * master * Math.pow(10, globalDb / 20);
  try { player.volume = Math.min(1, vol * master); } catch (e) {}
  if (yt && ytReady && yt.setVolume) yt.setVolume(Math.round(vol * master * 100));
}

// ---------- Connection & clock (plain HTTP, same address as this page) ----------
function connect() { pollLoop(); clockLoop(); }

function setOnline(on) {
  if (on === online) return;
  online = on;
  $("#conn").textContent = on ? "Connected" : "Reconnecting… keep this phone on the same Wi-Fi as the host";
}

async function pollLoop() {
  for (;;) {
    try {
      const r = await fetch("/poll?id=" + CLIENT_ID + "&name=" + encodeURIComponent(myName) + "&since=" + lastSeq, { cache: "no-store" });
      const j = await r.json();
      setOnline(true);
      // One bad event must never stall the feed.
      (j.events || []).forEach(e => { try { handle(e); } catch (err) { console.warn("event failed", e && e.t, err); } });
      if (typeof j.seq === "number") lastSeq = j.seq;
    } catch (e) {
      setOnline(false);
      await sleep(1000);
    }
    await sleep(250);
  }
}

function sleep(ms) { return new Promise(r => setTimeout(r, ms)); }

async function pingOnce() {
  const t0 = now();
  try {
    const r = await fetch("/ping?x=" + Math.random(), { cache: "no-store" });
    const j = await r.json();
    onPong(t0, now(), j.host);
  } catch (e) {}
}

async function clockLoop() {
  for (let i = 0; i < 30; i++) { await pingOnce(); await sleep(40); }   // quick burst to lock on
  for (;;) { await sleep(1500); await pingOnce(); }
}

function send(o) {
  if (o.t === "react") fetch("/react?id=" + CLIENT_ID + "&emoji=" + encodeURIComponent(o.emoji), { cache: "no-store" }).catch(() => {});
}

function onPong(t0, t1, host) {
  const rtt = t1 - t0;
  if (!(rtt >= 0 && rtt < 1)) return;
  samples.push({ off: host - (t0 + t1) / 2, rtt });
  if (samples.length > 80) samples.shift();
  const best = samples.slice().sort((a, b) => a.rtt - b.rtt).slice(0, Math.max(3, samples.length >> 2));
  const offs = best.map(s => s.off).sort((a, b) => a - b);
  const wasNew = !haveClock;
  offset = offs[offs.length >> 1];
  if (samples.length >= 5) {
    haveClock = true;
    $("#link").textContent = Math.round(best[0].rtt * 1000) + " ms link";
    if (wasNew) schedule();
  }
}

// ---------- Messages ----------
function handle(m) {
  switch (m.t) {
    case "state":
      master = m.master ?? 1;
      if (m.gains) setGains(m.gains);
      theme = m.theme || 0;
      state = { playing: !!m.playing, at: m.at || 0, pos: m.pos || 0 };
      if (m.track) { if (!track || track.id !== m.track.id) loadTrack(m.track); else schedule(); }
      else clearTrack();
      setLight(!!m.lightShow);
      if (m.countdownAt) countdownAt = m.countdownAt;
      transitions = !!m.transitions; fadeEv = m.fade || null;
      applyGain();
      break;
    case "track": state = { playing: false, at: 0, pos: 0 }; loadTrack(m); break;
    case "play": state = { playing: true, at: m.at, pos: m.pos }; schedule(); break;
    case "pause": state = { playing: false, at: 0, pos: m.pos }; stopAll(); safeSeek(m.pos); ytPause(m.pos); break;
    case "stop": clearTrack(); break;
    case "lightShow": lightLocalOff = false; setLight(m.on); break;
    case "theme": theme = m.index || 0; break;
    case "master": master = m.v; applyGain(); break;
    case "sound": setGains(m.gains); break;
    case "banner": showBanner(m.text, m.from); break;
    case "react": showReaction(m.emoji, m.from); break;
    case "countdown": countdownAt = m.at; break;
    case "transitions": transitions = !!m.on; break;
    case "fade": fadeEv = m.length > 0 ? m : null; break;
    case "sfx": playFx(m.kind, m.at); break;
    case "shoutLoad": loadShout(m.id); break;
    case "shout": playShout(m.id, m.at); break;
    case "freeze": frozen = !!m.on; break;
    case "potato":
      potato = m.holder || null; potatoBoom = !!m.boom;
      clearTimeout(boomTimer);
      if (potatoBoom) boomTimer = setTimeout(() => { potato = null; potatoBoom = false; }, 5000);
      break;
    case "spotlight":
      spot = m.name; clearTimeout(spotTimer); spotTimer = setTimeout(() => spot = null, 5000); break;
    case "guess":
      guessR = m; guessChoice = null; guessRes = null; buildGuess(); break;
    case "guessResult":
      guessR = null; guessRes = m; $("#guess").style.display = "none";
      clearTimeout(guessResTimer); guessResTimer = setTimeout(() => guessRes = null, 5000); break;
  }
  updateStatus();
}

function setGains(g) {
  if (!eqNodes.length || !g) return;
  eqNodes[0].gain.value = g[0]; eqNodes[1].gain.value = g[1]; eqNodes[2].gain.value = g[2];
  globalDb = g[3]; applyGain();
}

// ---------- Tracks ----------
function clearTrack() {
  track = null; buffer = null; stopAll(); ytStop();
  try { player.removeAttribute("src"); player.load(); } catch (e) {}
  $("#song").textContent = "Waiting for the host…";
  $("#yt").style.display = "none";
}

function loadTrack(t) {
  stopAll(); ytStop();
  track = { id: t.id, name: t.name, kind: t.kind, videoID: t.videoID, duration: t.duration || 0, ready: false };
  buffer = null;
  $("#song").textContent = t.name;
  $("#lightsong").textContent = t.name;
  if (t.kind === "youtube") {
    $("#yt").style.display = "block"; $("#pulse").style.display = "none";
    ytLoad(t.videoID);
  } else {
    $("#yt").style.display = "none"; $("#pulse").style.display = "";
    const id = t.id;
    player.onloadedmetadata = () => {
      if (!track || track.id !== id) return;
      track.ready = true;
      if (isFinite(player.duration)) track.duration = player.duration;
      updateStatus(); schedule();
    };
    player.onerror = () => { if (track && track.id === id) $("#status").textContent = "This browser couldn't load that song."; };
    player.src = "/song?id=" + encodeURIComponent(id);
    player.load();
    // Also decode the song for the precise engine used while the screen is on.
    fetch("/song?id=" + encodeURIComponent(id), { cache: "no-store" })
      .then(r => { if (!r.ok) throw new Error("http " + r.status); return r.arrayBuffer(); })
      .then(ab => new Promise((res, rej) => ctx.decodeAudioData(ab, res, rej)))
      .then(b => {
        if (!track || track.id !== id) return;
        buffer = b; track.ready = true; track.duration = b.duration;
        updateStatus(); schedule();          // switches to the precise engine if playing
      })
      .catch(() => {});                       // the audio element still works without it
    setTimeout(() => { if (track && track.id === id && !track.ready) { track.ready = true; updateStatus(); schedule(); } }, 2500);
  }
  if ("mediaSession" in navigator && window.MediaMetadata) {
    try { navigator.mediaSession.metadata = new MediaMetadata({ title: t.name, artist: "SyncSpeaker party" }); } catch (e) {}
  }
  updateStatus();
}

function timelinePos() {
  if (!state.playing) return state.pos;
  const h = hostNow();
  return h < state.at ? state.pos : state.pos + (h - state.at);
}

function stopAll() {
  clearTimeout(playStartTimer); clearInterval(driftTimer);
  try { player.pause(); player.playbackRate = 1; } catch (e) {}
  if (src) { try { src.onended = null; src.stop(); } catch (e) {} src = null; }
}

function screenOn() { return document.visibilityState !== "hidden"; }

function safeSeek(t) { try { player.currentTime = Math.max(0, t); } catch (e) {} }

function silentWav() {
  const n = 2205, b = new ArrayBuffer(44 + n * 2), v = new DataView(b);
  const w = (o, str) => { for (let i = 0; i < str.length; i++) v.setUint8(o + i, str.charCodeAt(i)); };
  w(0, "RIFF"); v.setUint32(4, 36 + n * 2, true); w(8, "WAVE"); w(12, "fmt ");
  v.setUint32(16, 16, true); v.setUint16(20, 1, true); v.setUint16(22, 1, true);
  v.setUint32(24, 22050, true); v.setUint32(28, 44100, true); v.setUint16(32, 2, true); v.setUint16(34, 16, true);
  w(36, "data"); v.setUint32(40, n * 2, true);
  return URL.createObjectURL(new Blob([b], { type: "audio/wav" }));
}

// Keep the audio element on the shared timeline, gently:
// measure for a few seconds, ignore small wobble, and correct rarely.
function drift() {
  if (!track || track.kind !== "file" || !state.playing) return;
  if (src) return;                                    // precise engine is playing; nothing to correct
  if (player.paused) { player.play().catch(() => {}); return; }
  const t = now();
  if (rateUntil && t < rateUntil) return;            // a correction is in progress
  if (rateUntil) { player.playbackRate = 1; rateUntil = 0; diffs = []; return; }
  const diff = player.currentTime - (timelinePos() + nudge / 1000);   // + ahead, - behind
  diffs.push(diff);
  if (diffs.length < 6) return;                      // ~3 s of readings
  const sorted = diffs.slice().sort((a, b) => a - b), med = sorted[sorted.length >> 1];
  diffs = [];
  if (lastSeek) { audioLead = Math.min(1, Math.max(0, audioLead - med)); lastSeek = false; }
  if (Math.abs(med) > 0.3 && t - lastSeekAt > 6) {
    lastSeekAt = t; lastSeek = true;
    safeSeek(timelinePos() + nudge / 1000 + audioLead);
  } else if (Math.abs(med) > 0.045) {
    // 1% faster or slower until the gap closes (40 ms takes 4 s).
    player.playbackRate = med > 0 ? 0.99 : 1.01;
    rateUntil = t + Math.min(8, Math.abs(med) / 0.01);
  }
}

// Context time at which a sound will actually come out of the speaker at local time `localAt`.
function ctxTimeFor(localAt) {
  if (ctx.getOutputTimestamp) {
    const ts = ctx.getOutputTimestamp();
    if (ts && ts.performanceTime > 0 && ts.contextTime > 0) return ts.contextTime + (localAt - ts.performanceTime / 1000);
  }
  return ctx.currentTime + (localAt - now()) - (ctx.outputLatency || ctx.baseLatency || 0);
}

function schedule() {
  if (!track || !state.playing || !haveClock) return;
  if (track.kind === "youtube") { ytPlay(); return; }
  if (screenOn() && buffer && ctx) scheduleExact(); else scheduleElement();
}

// Screen on: sample-exact start through the audio engine. No buffering, no drift, no hitches.
function scheduleExact() {
  stopAll();
  if (ctx.state !== "running" && ctx.resume) ctx.resume();
  let when = ctxTimeFor(state.at - offset);
  let pos = state.pos + nudge / 1000;
  const earliest = ctx.currentTime + 0.05;
  if (when < earliest) { pos += earliest - when; when = earliest; }
  if (pos < 0) { when -= pos; pos = 0; }
  if (pos >= buffer.duration) return;
  src = ctx.createBufferSource();
  src.buffer = buffer;
  src.connect(eqNodes[0]);
  src.start(when, pos);
}

// Screen locked (or song not decoded yet): the audio element, which iOS keeps playing.
function scheduleElement() {
  stopAll();
  diffs = []; rateUntil = 0;
  const delay = (state.at - offset) - now();
  const target = state.pos + nudge / 1000;
  if (delay > 0.4) {
    safeSeek(target);
    playStartTimer = setTimeout(() => player.play().catch(() => {}), Math.max(0, (delay - audioLead) * 1000));
  } else {
    safeSeek(target - delay + audioLead);
    player.play().catch(() => { $("#status").textContent = "Tap Re-sync to start the sound."; });
  }
  driftTimer = setInterval(drift, 500);
}

// ---------- YouTube ----------
function ytLoad(id) {
  ytReady = false; ytPrimed = false;
  const make = () => {
    if (yt) { try { yt.destroy(); } catch (e) {} }
    $("#yt").innerHTML = '<div id="ytp"></div>';
    yt = new YT.Player("ytp", {
      videoId: id, width: "100%", height: "100%",
      playerVars: { playsinline: 1, controls: 0, disablekb: 1, rel: 0, fs: 0, iv_load_policy: 3 },
      events: {
        onReady: () => { yt.mute(); yt.playVideo(); },
        onStateChange: ev => {
          if (ev.data === 1 && !ytPrimed) {
            ytPrimed = true; yt.pauseVideo(); yt.seekTo(0, true); yt.unMute();
            setTimeout(() => { ytReady = true; track && (track.ready = true, track.duration = yt.getDuration()); applyGain(); updateStatus(); schedule(); }, 300);
          }
        },
        onError: ev => { $("#status").textContent = "YouTube won't play this video here (error " + ev.data + ")."; }
      }
    });
  };
  if (window.YT && YT.Player) make();
  else {
    window.onYouTubeIframeAPIReady = make;
    if (!ytApiLoaded) { ytApiLoaded = true; const s = document.createElement("script"); s.src = "https://www.youtube.com/iframe_api"; document.head.appendChild(s); }
  }
}

function ytStop() {
  clearTimeout(ytStartTimer); clearInterval(ytDrift);
  if (yt) { try { yt.destroy(); } catch (e) {} yt = null; }
  ytReady = false;
}

function ytPause(pos) {
  clearTimeout(ytStartTimer); clearInterval(ytDrift);
  if (yt && ytReady) { yt.pauseVideo(); yt.seekTo(Math.max(0, pos), true); }
}

function ytPlay() {
  if (!yt || !ytReady) return;
  clearTimeout(ytStartTimer); clearInterval(ytDrift);
  const delay = (state.at - offset) - now();
  const pos = state.pos + nudge / 1000;
  if (delay > 0.15) {
    yt.pauseVideo(); yt.seekTo(Math.max(0, pos), true);
    ytStartTimer = setTimeout(() => yt && yt.playVideo(), delay * 1000);
  } else {
    yt.seekTo(Math.max(0, pos - delay + ytLead), true); yt.playVideo();
  }
  ytDrift = setInterval(() => {
    if (!state.playing || !yt || !ytReady) return;
    const expected = timelinePos() + nudge / 1000;
    const diff = yt.getCurrentTime() - expected;
    if (ytLastSeek) { ytLead = Math.min(1.2, Math.max(0, ytLead - diff)); ytLastSeek = false; }
    if (Math.abs(diff) > 0.12) { yt.seekTo(Math.max(0, timelinePos() + nudge / 1000 + ytLead), true); ytLastSeek = true; }
  }, 2000);
}

// ---------- Fades (same math as the app) ----------
function musicFade() {
  let g = 1;
  if (transitions && state.playing && track && track.duration > 10) {
    const p = timelinePos();
    g *= Math.min(1, Math.max(0, (track.duration - p) / 4));
    if (p < 1.5) g *= Math.max(0.05, p / 1.5);
  }
  if (fadeEv && haveClock) {
    const x = Math.min(1, Math.max(0, (hostNow() - fadeEv.start) / fadeEv.length));
    g *= fadeEv.out ? 1 - x : x;
  }
  return g;
}

// ---------- Soundboard: same synth recipe as the app ----------
function makeRng() { let st = 12345; return () => { st = (Math.imul(st, 1664525) + 1013904223) >>> 0; return (st >>> 8) / 16777216 * 2 - 1; }; }
function renderFx(kind, sr) {
  const rng = makeRng(), frac = x => x - Math.floor(x);
  let out;
  if (kind === 0) {                       // air horn
    const n = Math.floor(sr * 1.35); out = new Float32Array(n);
    const blasts = [[0, 0.17], [0.24, 0.41], [0.48, 1.35]];
    for (let i = 0; i < n; i++) {
      const t = i / sr, b = blasts.find(b => t >= b[0] && t < b[1]); if (!b) continue;
      const local = t - b[0], len = b[1] - b[0];
      const env = Math.min(local / 0.015, 1) * Math.min((len - local) / 0.04, 1);
      const vib = 1 + 0.006 * Math.sin(2 * Math.PI * 6 * t);
      let v = 0; for (const f of [466, 470, 587, 698]) v += 2 * frac(t * f * vib) - 1;
      out[i] = Math.max(-0.9, Math.min(0.9, v * 0.32)) * env;
    }
  } else if (kind === 1) {                // drum roll
    const n = Math.floor(sr * 2.4); out = new Float32Array(n);
    for (let hitT = 0; hitT < 1.6; hitT += 0.04) {
      const start = Math.floor(hitT * sr), amp = 0.25 + 0.55 * (hitT / 1.6);
      for (let j = 0; j < Math.floor(sr * 0.03) && start + j < n; j++) out[start + j] += rng() * amp * Math.exp(-j / (sr * 0.008));
    }
    const crash = Math.floor(1.65 * sr);
    for (let j = 0; j < n - crash; j++) out[crash + j] += rng() * 0.8 * Math.exp(-j / (sr * 0.25));
    for (let i = 0; i < n; i++) out[i] = Math.max(-0.95, Math.min(0.95, out[i]));
  } else if (kind === 2) {                // applause
    const n = Math.floor(sr * 2.6); out = new Float32Array(n);
    for (let c = 0; c < 170; c++) {
      const start = Math.floor((rng() * 0.5 + 0.5) * (n - Math.floor(sr * 0.05))), amp = 0.18 + 0.12 * rng();
      let prev = 0;
      for (let j = 0; j < Math.floor(sr * 0.02) && start + j < n; j++) { const w = rng(), hp = w - prev; prev = w; out[start + j] += hp * amp * Math.exp(-j / (sr * 0.004)); }
    }
    for (let i = 0; i < n; i++) { const t = i / n; out[i] = Math.max(-0.95, Math.min(0.95, out[i] * Math.min(t / 0.1, 1) * Math.min((1 - t) / 0.3, 1))); }
  } else {                                // record scratch
    const n = Math.floor(sr * 0.7); out = new Float32Array(n); let phase = 0;
    for (let i = 0; i < n; i++) {
      const t = i / sr, sweep = t < 0.3 ? 220 + 2600 * (t / 0.3) : 2820 - 2500 * ((t - 0.3) / 0.4);
      phase += sweep / sr;
      const env = Math.min(t / 0.02, 1) * Math.min((0.7 - t) / 0.1, 1);
      out[i] = (0.45 * Math.sin(2 * Math.PI * phase) + 0.35 * rng() * Math.abs(Math.sin(2 * Math.PI * phase * 0.5))) * env;
    }
  }
  return out;
}
function fxBuffer(kind) {
  if (fxCache[kind]) return fxCache[kind];
  const data = renderFx(kind, ctx.sampleRate), b = ctx.createBuffer(1, data.length, ctx.sampleRate);
  b.getChannelData(0).set(data); fxCache[kind] = b; return b;
}
function playBufferAt(buf, hostAt) {
  if (!ctx || !haveClock) return;
  if (ctx.state !== "running" && ctx.resume) ctx.resume();
  const s = ctx.createBufferSource(); s.buffer = buf; s.connect(ctx.destination);
  s.start(Math.max(ctx.currentTime + 0.01, ctxTimeFor(hostAt - offset)));
}
function playFx(kind, at) { if (ctx && kind >= 0 && kind <= 3) playBufferAt(fxBuffer(kind), at); }
function loadShout(id) {
  fetch("/shout?id=" + encodeURIComponent(id)).then(r => r.arrayBuffer())
    .then(ab => new Promise((res, rej) => ctx.decodeAudioData(ab, res, rej)))
    .then(b => { shoutBufs[id] = b; }).catch(() => {});
}
function playShout(id, at) { if (shoutBufs[id]) playBufferAt(shoutBufs[id], at); }

// ---------- Games ----------
function buildGuess() {
  const box = $("#guessChoices"); box.innerHTML = "";
  guessR.choices.forEach(c => {
    const b = document.createElement("button"); b.className = "c"; b.textContent = c;
    b.onclick = () => {
      if (guessChoice) return;
      guessChoice = c; b.classList.add("on");
      $("#guessNote").textContent = "Locked in. Waiting for the others…";
      fetch("/answer?id=" + CLIENT_ID + "&round=" + guessR.round + "&choice=" + encodeURIComponent(c), { cache: "no-store" }).catch(() => {});
    };
    box.appendChild(b);
  });
  $("#guessNote").textContent = "";
  $("#guess").style.display = "flex";
}

function renderGame() {
  const g = $("#game"), pb = $("#potatoBar");
  let cls = "overlay", bar = "";
  let show = null;
  if (guessRes) show = [guessRes.winner ? "🏆" : "🤷", guessRes.winner ? guessRes.winner + " got it!" : "Nobody got it", "It was “" + guessRes.answer + "”"];
  else if (spot) { if (spot === myName) { show = ["🔦", "YOU!", ""]; cls = "overlay spot"; } else show = ["🔦", spot, "is in the spotlight"]; }
  else if (potato && potatoBoom) show = ["💥", potato === myName ? "BOOM! You're out" : "BOOM!", potato === myName ? "" : potato + " is out"];
  else if (potato && potato === myName) { show = ["💣", "You have the bomb!", "Pass it on…"]; cls = "overlay held"; }
  else if (frozen) show = ["🧊", "FREEZE!", "Don't move…"];
  if (potato && !potatoBoom && potato !== myName) bar = "💣 " + potato + " has the bomb";
  setText("#potatoBar", bar);
  setStyle(pb, "pb", "display", bar ? "block" : "none");
  if (shown.gcls !== cls) { shown.gcls = cls; g.className = cls; }
  if (show) {
    setText("#game .e", show[0]); setText("#game .t", show[1]); setText("#game .s", show[2]);
  }
  setStyle(g, "g", "display", show ? "flex" : "none");
  if (guessR) {
    const left = Math.max(0, guessR.ends - hostNow());
    setText("#guessLeft", hostNow() < guessR.at ? "Get ready…" : Math.ceil(left) + "s left");
  }
}

// ---------- UI ----------
function updateStatus() {
  let s = "";
  if (!track) s = "";
  else if (!track.ready) s = track.kind === "youtube" ? "Loading from YouTube…" : "Getting the song…";
  else s = state.playing ? "Playing in sync" : "Paused";
  $("#status").textContent = s;
}

function buildEmojiBar() {
  ["#emojiBar", "#lightEmojis"].forEach(sel => {
    const bar = $(sel); bar.innerHTML = "";
    EMOJIS.forEach(e => { const b = document.createElement("button"); b.textContent = e; b.onclick = () => send({ t: "react", emoji: e }); bar.appendChild(b); });
  });
}

$("#vol").oninput = e => { vol = +e.target.value; applyGain(); };
$("#nudge").oninput = e => {
  nudge = +e.target.value;
  $("#nudgeLbl").textContent = nudge === 0 ? "in sync" : nudge > 0 ? nudge + " ms earlier" : (-nudge) + " ms later";
};
$("#nudge").onchange = () => schedule();
$("#resync").onclick = () => { if (ctx && ctx.resume) ctx.resume(); schedule(); };
$("#lightBtn").onclick = () => { lightLocalOff = false; showLight(true); };
$("#lightX").onclick = () => { lightLocalOff = true; showLight(false); };

function setLight(on) { lightOn = on; showLight(on && !lightLocalOff); }
function showLight(on) { $("#light").style.display = on ? "flex" : "none"; }

let bannerTimer = null;
function showBanner(text, from) {
  const el = $("#banner");
  el.querySelector(".t").textContent = text;
  el.querySelector(".f").textContent = from || "";
  el.style.display = "flex";
  clearTimeout(bannerTimer);
  bannerTimer = setTimeout(() => el.style.display = "none", 6000);
}

function showReaction(emoji, from) {
  const el = document.createElement("div");
  el.className = "react";
  el.innerHTML = '<div class="e"></div><div class="n"></div>';
  el.querySelector(".e").textContent = emoji;
  el.querySelector(".n").textContent = from || "";
  el.style.left = (12 + Math.random() * 76) + "%";
  el.style.top = "80%";
  $("#reacts").appendChild(el);
  requestAnimationFrame(() => requestAnimationFrame(() => { el.style.transform = "translateY(-55vh)"; el.style.opacity = "0"; }));
  setTimeout(() => el.remove(), 3100);
}

function hsl(h, s, l) { return "hsl(" + Math.round(h * 360) + "," + Math.round(s * 100) + "%," + Math.round(l * 100) + "%)"; }
function themeColor(th, t, lv) {
  const l = 0.12 + 0.45 * lv;
  const band = (lo, hi) => lo + (hi - lo) * (0.5 - 0.5 * Math.cos(t * 2 * Math.PI));
  switch (th) {
    case 1: return hsl([0.88, 0.52, 0.25][Math.floor(t * 3) % 3], 1, l);
    case 2: return hsl(band(0, 0.11), 0.95, l);
    case 3: return hsl(band(0.48, 0.66), 0.85, l);
    case 4: return hsl(band(0.22, 0.42), 0.8, l);
    default: return hsl(t, 0.85, l);
  }
}

const tdata = new Uint8Array(1024);
const shown = {};
function setText(sel, v) { if (shown[sel] !== v) { shown[sel] = v; $(sel).textContent = v; } }
function setStyle(el, key, prop, v) { if (shown[key] !== v) { shown[key] = v; el.style[prop] = v; } }
let lastFrame = 0;
function frame(ts) {
  requestAnimationFrame(frame);
  if (ts - lastFrame < 33) return;                   // ~30 fps is plenty
  lastFrame = ts;
  // Loudness
  if (false) {
    const beat = timelinePos() * 2;
    level = state.playing ? 0.45 + 0.5 * Math.exp(-(beat - Math.floor(beat)) * 6) : 0;
  } else if (src && analyser) {
    analyser.getByteTimeDomainData(tdata);
    let sum = 0; for (let i = 0; i < tdata.length; i++) { const v = (tdata[i] - 128) / 128; sum += v * v; }
    const db = 20 * Math.log10(Math.max(Math.sqrt(sum / tdata.length), 1e-5));
    level = Math.min(1, Math.max(0, (db + 50) / 50));
  } else if (state.playing) {
    const beat = timelinePos() * 2;
    level = 0.45 + 0.5 * Math.exp(-(beat - Math.floor(beat)) * 6);
  } else level = 0;
  if (level > 0.55 && level > avg * 1.12) flash = 1;
  avg = avg * 0.92 + level * 0.08;
  flash = Math.max(0, flash - 0.12);

  // Fades (Android/desktop browsers; iPhone browsers ignore page volume)
  try { const want = Math.min(1, vol * master * musicFade()); if (Math.abs(player.volume - want) > 0.02) player.volume = want; } catch (e) {}
  // Visualizer bars (beat-driven), only while playing
  if (state.playing || shown.barsOn) {
    shown.barsOn = state.playing;
    const bars = $("#bars").children, tp = timelinePos();
    for (let i = 0; i < bars.length; i++) {
      const v = state.playing ? Math.max(0, Math.min(1, level * (1 - i * 0.035) + 0.15 * Math.sin(tp * 3 + i * 0.9))) : 0;
      bars[i].style.height = Math.round(Math.max(4, v * 70)) + "px";
    }
  }
  renderGame();

  // Progress
  const pos = timelinePos(), dur = (track && track.duration) || 0;
  setStyle($("#prog"), "prog", "width", (dur ? Math.min(100, pos / dur * 100) : 0).toFixed(1) + "%");
  setText("#cur", fmt(Math.min(pos, dur || pos)));
  setText("#dur", fmt(dur));

  // Light show
  if ($("#light").style.display === "flex") {
    const hue = ((pos / 8) % 1 + 1) % 1;
    const c = themeColor(theme, hue, level);
    $("#light").style.background = flash > 0.05 ? "linear-gradient(rgba(255,255,255," + (flash * 0.7) + "),rgba(255,255,255," + (flash * 0.7) + ")), " + c : c;
  }

  // Countdown
  const cd = $("#count");
  if (countdownAt != null && haveClock) {
    const left = countdownAt - hostNow();
    if (left > -1.2) {
      const n = Math.ceil(left);
      setText("#count .t", n > 0 ? String(Math.min(n, 3)) : "DROP!");
      setStyle(cd, "cd", "display", "flex");
    } else { setStyle(cd, "cd", "display", "none"); countdownAt = null; }
  } else setStyle(cd, "cd", "display", "none");
}
</script>
</body></html>
"""#
}
