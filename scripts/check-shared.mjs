// Checks the files in shared/ and runs a reference version of the rules both apps follow
// against shared/tests/*.json. The Mac and Windows tests run the same cases.
//   node scripts/check-shared.mjs
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const load = (p) => JSON.parse(readFileSync(join(root, p), "utf8"));
let failures = 0;
const check = (ok, what) => { if (!ok) { failures++; console.error("✗ " + what); } };
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

// ---- Strings: both languages have the same keys, and every {placeholder} matches.
const en = load("shared/strings/en.json"), ta = load("shared/strings/ta.json");
for (const k of Object.keys(en)) {
  check(k in ta, `ta.json is missing "${k}"`);
  const ph = (s) => (s.match(/\{[a-z]+\}/g) || []).sort().join();
  if (k in ta) check(ph(en[k]) === ph(ta[k]), `"${k}" has different placeholders in en and ta`);
}
for (const k of Object.keys(ta)) check(k in en, `en.json has no "${k}"`);

// ---- Presets
const presets = load("shared/presets.json");
check(presets.presets.some((p) => p.id === presets.default), "the default preset exists");
for (const p of presets.presets) {
  check(p.label in en, `preset label ${p.label} is in en.json`);
  check(p.kind === "video" || p.kind === "audio", `preset ${p.id} kind`);
}
const errors = load("shared/errors.json");
for (const r of errors.rules) check(r.message in en, `error message ${r.message} is in en.json`);
check(errors.fallback.message in en, "fallback error message is in en.json");

const progress = load("shared/progress.json");
const DEFAULT_TEMPLATE = progress.defaultTemplate;

// ---- Reference rules
function num(s) {
  if (s === undefined || s === "NA" || s === "") return null;
  if (!/^-?\d+(\.\d+)?$/.test(s)) return null;
  return Number(s);
}
function parseLine(raw) {
  const line = raw.trim();
  if (line.startsWith(progress.donePrefix)) {
    const path = line.slice(progress.donePrefix.length);
    return path ? { type: "done", path } : null;
  }
  if (line.startsWith(progress.progressPrefix)) {
    const parts = line.split("|");
    if (parts.length < 7) return null;
    const downloaded = num(parts[2]);
    const total = num(parts[3]) ?? num(parts[4]);
    let fraction = null;
    if (downloaded !== null && total !== null && total > 0) fraction = Math.min(1, downloaded / total);
    return { type: "progress", status: parts[1], downloaded, total, speed: num(parts[5]), eta: num(parts[6]), fraction };
  }
  const m = line.match(/^\[([A-Za-z0-9]+)\]/);
  if (m && progress.postprocessors.includes(m[1])) return { type: "processing" };
  return null;
}
function classify(text) {
  const t = text.toLowerCase();
  for (const r of errors.rules) if (r.phrases.some((p) => t.includes(p))) return r.kind;
  return errors.fallback.kind;
}
function normalizeUrl(input) {
  let s = input.trim();
  if (!s || s.length > 2048 || /\s/.test(s)) return null;
  const scheme = s.match(/^([A-Za-z][A-Za-z0-9+.-]*):/);
  if (!scheme) {
    if (!/^[A-Za-z0-9]/.test(s) || !/^[^/]+\.[A-Za-z]{2,}/.test(s)) return null;
    s = "https://" + s;
  } else if (!/^https?$/i.test(scheme[1])) return null;
  const rest = s.replace(/^https?:\/\//i, "");
  if (s.length === rest.length) return null;
  const host = rest.split(/[/?#]/)[0];
  if (!host || !/^[A-Za-z0-9.-]+(:\d+)?$/.test(host) || !host.includes(".")) return null;
  return s;
}
function wantsSingleVideo(url) {
  const u = new URL(url);
  const host = u.hostname.toLowerCase();
  if ((host === "youtu.be" || host.endsWith(".youtu.be")) && u.pathname.length > 1) return true;
  if (u.searchParams.has("v")) return true;
  return /^\/(shorts|live)\//.test(u.pathname);
}
function findChecksum(text, asset) {
  const hex = /^[0-9a-fA-F]{64}$/;
  const lines = text.split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
  const base = (t) => t.replace(/^\*/, "").split(/[\\/]/).pop();
  let all = [];
  for (const line of lines) {
    const tokens = line.split(/\s+/);
    const h = tokens.find((t) => hex.test(t));
    if (!h) continue;
    all.push({ h, tokens });
    if (tokens.some((t) => t !== h && base(t) === asset)) return h.toLowerCase();
  }
  // One hash in the file, alone on its line or with the file named elsewhere (PowerShell's list format).
  const named = lines.some((l) => l.split(/\s+/).some((t) => base(t) === asset));
  if (all.length === 1 && (all[0].tokens.length === 1 || named)) return all[0].h.toLowerCase();
  return null;
}
function safeTemplate(t) {
  const s = (t || "").trim();
  if (!s || s.includes("..")) return DEFAULT_TEMPLATE;
  return s;
}
function downloadArgs(i) {
  const preset = presets.presets.find((p) => p.id === i.preset) || presets.presets.find((p) => p.id === presets.default);
  const a = ["--ignore-config", "--newline", "--progress", "--no-simulate", "--no-mtime", "--encoding", "utf-8",
    "--progress-template", progress.progressTemplate, "--print", progress.donePrint, "--ffmpeg-location", i.ffmpeg];
  if (i.deno) a.push("--js-runtimes", "deno:" + i.deno);
  if (i.noPlaylist) a.push("--no-playlist");
  a.push("-P", i.folder, "-o", safeTemplate(i.template), "-f", preset.format, ...preset.args);
  if (i.subtitles === "embed" && preset.kind === "video") a.push("--write-subs", "--write-auto-subs", "--sub-langs", i.subtitleLanguage, "--embed-subs");
  if (i.subtitles === "srt") a.push("--write-subs", "--write-auto-subs", "--sub-langs", i.subtitleLanguage, "--convert-subs", "srt");
  a.push("--", i.url);
  return a;
}
function infoArgs(i) {
  const a = ["--ignore-config", "--no-warnings", "--encoding", "utf-8", "--dump-single-json", "--flat-playlist"];
  if (i.deno) a.push("--js-runtimes", "deno:" + i.deno);
  if (i.noPlaylist) a.push("--no-playlist");
  a.push("--", i.url);
  return a;
}
function parseInfo(j) {
  const n = (v) => (typeof v === "number" ? v : null);
  const s = (v) => (typeof v === "string" && v ? v : null);
  let thumb = s(j.thumbnail);
  if (!thumb && Array.isArray(j.thumbnails)) {
    let best = null;
    for (const t of j.thumbnails) if (s(t.url) && (best === null || (t.preference ?? 0) >= (best.preference ?? 0))) best = t;
    thumb = best ? best.url : null;
  }
  const isPlaylist = j._type === "playlist";
  const langs = [...new Set([...Object.keys(j.subtitles || {}), ...Object.keys(j.automatic_captions || {})])].filter((l) => l !== "live_chat").sort();
  const entries = [];
  for (const e of (isPlaylist ? j.entries || [] : [])) {
    const id = s(e.id) || "";
    let url = s(e.url);
    if (!url || !/^https?:\/\//i.test(url)) url = id ? "https://www.youtube.com/watch?v=" + id : null;
    if (!url) continue;
    entries.push({ id, title: s(e.title) || id, url, duration: n(e.duration) });
  }
  return { isPlaylist, id: s(j.id) || "", title: s(j.title) || s(j.id) || "", channel: s(j.channel) || s(j.uploader),
    duration: n(j.duration), thumbnail: thumb, url: s(j.webpage_url) || s(j.original_url), subtitleLanguages: langs, entries };
}

for (const c of load("shared/tests/progress-cases.json").cases) check(same(parseLine(c.line), c.expect), `progress line ${JSON.stringify(c.line)} → ${JSON.stringify(parseLine(c.line))}`);
for (const c of load("shared/tests/error-cases.json").cases) check(classify(c.text) === c.kind, `error ${JSON.stringify(c.text)} → ${classify(c.text)}`);
for (const c of load("shared/tests/url-cases.json").cases) {
  const got = normalizeUrl(c.input);
  check(got === c.normalized, `url ${JSON.stringify(c.input)} → ${got}`);
  if (got) check(wantsSingleVideo(got) === c.noPlaylist, `noPlaylist for ${got}`);
}
for (const c of load("shared/tests/checksum-cases.json").cases) check(findChecksum(c.sums, c.asset) === c.expect, `checksum for ${c.asset} in ${JSON.stringify(c.sums).slice(0, 60)}`);
const args = load("shared/tests/argument-cases.json");
for (const c of args.download) check(same(downloadArgs(c.input), c.expect), `download args: ${c.name}\n  got ${JSON.stringify(downloadArgs(c.input))}`);
for (const c of args.info) check(same(infoArgs(c.input), c.expect), `info args: ${c.name}`);
for (const c of load("shared/tests/info-cases.json").cases) check(same(parseInfo(c.json), c.expect), `info: ${c.name}\n  got ${JSON.stringify(parseInfo(c.json))}`);

if (failures) { console.error(`${failures} check(s) failed`); process.exit(1); }
console.log("✓ shared/ is consistent and every case passes");
