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
  if (p.help) check(p.help in en, `preset help ${p.help} is in en.json`);
  check(!p.args.includes("--merge-output-format"), `preset ${p.id} leaves the container to the app`);
}
for (const b of presets.options.speedLimits) check(b === "" || cleanSpeed(b) === b, `speed choice ${b} is valid`);
const sites = load("shared/sites.json");
check(sites.listUrl.startsWith("https://") && sites.popular.length > 0, "sites.json has a list link and popular sites");
for (const x of sites.popular) check(x.name && x.hosts.length > 0 && x.hosts.every((h) => /^[a-z0-9.-]+\.[a-z]+$/.test(h) && !h.startsWith("www.")), `site ${x.name} has plain host names`);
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
  if (line.startsWith(progress.existsPrefix) && line.endsWith(progress.existsSuffix)) {
    const path = line.slice(progress.existsPrefix.length, -progress.existsSuffix.length);
    return path ? { type: "exists", path } : null;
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
// "90", "1:30" or "1:02:45" → seconds; "" → null; anything else → NaN.
function parseTime(t) {
  const s = (t || "").trim();
  if (!s) return null;
  let m;
  if ((m = s.match(/^(\d{1,6})$/))) return Number(m[1]);
  if ((m = s.match(/^(\d{1,4}):([0-5]\d)$/))) return Number(m[1]) * 60 + Number(m[2]);
  if ((m = s.match(/^(\d{1,3}):([0-5]\d):([0-5]\d)$/))) return Number(m[1]) * 3600 + Number(m[2]) * 60 + Number(m[3]);
  return NaN;
}
// The part of the video to keep: "*start-end" for --download-sections, null for the whole video, "invalid" when the times don't make sense.
function sectionSpec(start, end) {
  const a = parseTime(start), b = parseTime(end);
  if (Number.isNaN(a) || Number.isNaN(b)) return "invalid";
  if (a === null && b === null) return null;
  const from = a ?? 0;
  if (b !== null && b <= from) return "invalid";
  if (from === 0 && b === null) return null;
  return `*${from}-${b === null ? "inf" : b}`;
}
function cleanLanguages(s) {
  const out = [];
  for (const raw of (s || "").split(",")) {
    const t = raw.trim();
    if (/^[A-Za-z0-9][A-Za-z0-9_-]{0,19}$/.test(t) && !out.includes(t)) out.push(t);
  }
  return out.length ? out.join(",") : "en";
}
function cleanSpeed(s) {
  const t = (s || "").trim().toUpperCase();
  return /^[1-9]\d{0,5}(\.\d{1,2})?[KMG]?$/.test(t) ? t : null;
}
function cleanProxy(s) {
  const t = (s || "").trim();
  return /^(https?|socks4a?|socks5h?):\/\/[^\s]+$/i.test(t) ? t : null;
}
function cleanBrowser(s) {
  const t = (s || "").trim().toLowerCase();
  return presets.options.cookieBrowsers.includes(t) ? t : null;
}
function networkArgs(i) {
  const a = [];
  const browser = cleanBrowser(i.cookiesBrowser), proxy = cleanProxy(i.proxy), speed = cleanSpeed(i.speedLimit);
  if (browser) a.push("--cookies-from-browser", browser);
  if (proxy) a.push("--proxy", proxy);
  if (speed) a.push("-r", speed);
  return a;
}
function downloadArgs(i) {
  const preset = presets.presets.find((p) => p.id === i.preset) || presets.presets.find((p) => p.id === presets.default);
  const video = preset.kind === "video";
  const a = ["--ignore-config", "--newline", "--no-quiet", "--progress", "--progress-delta", "0.2", "--no-simulate", "--no-mtime", "--encoding", "utf-8",
    "--progress-template", progress.progressTemplate, "--print", progress.donePrint, "--ffmpeg-location", i.ffmpeg];
  if (i.deno) a.push("--js-runtimes", "deno:" + i.deno);
  a.push(...networkArgs(i));
  if (i.noPlaylist) a.push("--no-playlist");
  a.push("-P", i.folder, "-o", safeTemplate(i.template), "-f", preset.format, ...preset.args);
  if (video) {
    // A site may offer one file that needs no merging, so MKV is also asked for by remuxing (it holds any codec).
    const container = presets.containers.includes(i.container) ? i.container : presets.containers[0];
    a.push("--merge-output-format", container);
    if (container === "mkv") a.push("--remux-video", "mkv");
  }
  const subs = ["--write-subs", ...(i.autoSubtitles ? ["--write-auto-subs"] : []), "--sub-langs", cleanLanguages(i.subtitleLanguages)];
  if (i.subtitles === "embed" && video) a.push(...subs, "--embed-subs");
  if (i.subtitles === "srt") a.push(...subs, "--convert-subs", "srt");
  if (i.embedExtras) {
    a.push("--embed-metadata", "--embed-chapters");
    if (preset.thumbnail !== false) a.push("--embed-thumbnail");
  }
  if (i.sponsorBlock === "mark") a.push("--sponsorblock-mark", "all");
  if (i.sponsorBlock === "remove") a.push("--sponsorblock-remove", "default");
  const section = sectionSpec(i.sectionStart, i.sectionEnd);
  if (section && section !== "invalid") a.push("--download-sections", section, "--force-keyframes-at-cuts");
  a.push("--", i.url);
  return a;
}
function infoArgs(i) {
  const a = ["--ignore-config", "--no-warnings", "--encoding", "utf-8", "--dump-single-json", "--flat-playlist", "--use-extractors", "default,-generic"];
  if (i.deno) a.push("--js-runtimes", "deno:" + i.deno);
  const browser = cleanBrowser(i.cookiesBrowser), proxy = cleanProxy(i.proxy);
  if (browser) a.push("--cookies-from-browser", browser);
  if (proxy) a.push("--proxy", proxy);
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
  let maxHeight = null, audio = null;
  const tiers = [4320, 2160, 1440, 1080, 720, 480, 360, 240, 144], fpsByTier = new Map();
  for (const f of Array.isArray(j.formats) ? j.formats : []) {
    if (f.vcodec === "none") {
      if (typeof f.acodec === "string" && f.acodec !== "none" && typeof f.abr === "number") audio = Math.max(audio ?? 0, f.abr);
      continue;
    }
    if (typeof f.height !== "number") continue;
    if (maxHeight === null || f.height > maxHeight) maxHeight = f.height;
    const named = typeof f.format_note === "string" ? f.format_note.match(/^(\d{3,4})p(\d{2,3})?/) : null;
    const w = typeof f.width === "number" ? f.width : null;
    const short = w === null ? f.height : Math.min(w, f.height), long = w === null ? f.height * 16 / 9 : Math.max(w, f.height);
    const tier = named ? Number(named[1]) : tiers.find((t) => short >= t * 0.95 || long >= t * 16 / 9 * 0.95);
    if (tier === undefined) continue;
    const fps = named && named[2] ? Number(named[2]) : typeof f.fps === "number" ? Math.round(f.fps) : 0;
    fpsByTier.set(tier, Math.max(fpsByTier.get(tier) ?? 0, fps));
  }
  const qualities = [...fpsByTier.keys()].sort((a, b) => b - a).map((h) => ({ height: h, fps: fpsByTier.get(h) || null }));
  return { isPlaylist, id: s(j.id) || "", title: s(j.title) || s(j.id) || "", channel: s(j.channel) || s(j.uploader),
    duration: n(j.duration), thumbnail: thumb, url: s(j.webpage_url) || s(j.original_url), subtitleLanguages: langs, maxHeight, entries,
    qualities, audioKbps: audio === null ? null : Math.round(audio), sizes: isPlaylist ? {} : estimateSizes(j, qualities) };
}

// What each preset would download, in bytes, going by the sizes the site gives. yt-dlp lists formats worst to best
// (its own order), so among equals the last one wins; a video preset's -S puts resolution, frame rate and H.264 first.
const VCODECS = [/^av0?1/, /^vp0?9\.0?2/, /^vp0?9/, /^([hx]265|he?vc?)/, /^([hx]264|avc)/, /^vp0?8/, /^(mp4v|h263)/, /^theora/];
const ACODECS = [/^[af]lac/, /^(wav|aiff)/, /^opus/, /^(vorbis|ogg)/, /^aac/, /^mp?4a?/, /^mp3/, /^ac-?4/, /^e-?a?c-?3/, /^ac-?3/, /^dts/];
// yt-dlp's rank for a codec, with "no better than" a limit: the limit itself is best, then older ones, then newer ones.
function codecRank(list, value, limit) {
  const total = list.length + 3;   // yt-dlp's lists end with: unknown, missing, none
  let rank;
  if (value === null) rank = 2;
  else if (value.toLowerCase().startsWith("none")) rank = 1;
  else { const i = list.findIndex((r) => r.test(value.toLowerCase())); rank = i < 0 ? 3 : total - i; }
  const max = total - limit;
  return rank <= max ? rank : -rank;
}
function pick(formats, height) {
  const key = (f) => {
    const sides = [f.width, f.height].filter((n) => typeof n === "number" && n > 0);
    const res = sides.length ? Math.min(...sides) : 0;
    return [typeof f.preference === "number" ? f.preference : -1, height === null || res <= height ? res : -res,
      typeof f.fps === "number" ? f.fps : -1, codecRank(VCODECS, f.vcodec ?? null, 4), codecRank(ACODECS, f.acodec ?? null, 5)];
  };
  let best = null, bestKey = null;
  for (const f of formats) {
    const k = key(f);
    const i = bestKey === null ? -1 : k.findIndex((n, j) => n !== bestKey[j]);
    if (i < 0 || k[i] > bestKey[i]) { best = f; bestKey = k; }   // equal: the later one
  }
  return best;
}
function formatBytes(f, duration) {
  for (const n of [f.filesize, f.filesize_approx]) if (typeof n === "number" && n > 0) return n;
  return typeof f.tbr === "number" && f.tbr > 0 && duration > 0 ? f.tbr * 125 * duration : null;
}
function chosenFormats(preset, formats) {
  const last = (list) => (list.length ? list[list.length - 1] : null);
  const video = formats.filter((f) => f.vcodec !== "none"), audio = formats.filter((f) => f.vcodec === "none" && f.acodec !== "none");
  if (preset.kind === "audio") {
    // Only audio that is saved as it is has a size to show; a conversion's size isn't known beforehand.
    if (preset.id === "audio-m4a") { const a = last(audio.filter((f) => f.ext === "m4a")); return a ? [a] : null; }
    if (preset.id === "audio-opus") { const a = last(audio.filter((f) => f.acodec === "opus")); return a ? [a] : null; }
    return null;
  }
  const whole = video.filter((f) => f.acodec !== "none");
  if (preset.id === "video-compat") {
    const avc = video.filter((f) => (f.vcodec ?? "").startsWith("avc1"));
    const a = last(audio.filter((f) => f.ext === "m4a")) ?? last(audio);
    const v = a ? last(avc) ?? last(video) : last(whole.filter((f) => (f.vcodec ?? "").startsWith("avc1"))) ?? last(whole) ?? last(video);
    return v ? (v.acodec !== "none" || !a ? [v] : [v, avc.length ? a : last(audio)]) : null;
  }
  const a = pick(audio, preset.height ?? null);
  const v = pick(a ? video : whole.length ? whole : video, preset.height ?? null);
  return v ? (v.acodec !== "none" || !a ? [v] : [v, a]) : null;
}
function estimateSizes(j, qualities) {
  const formats = Array.isArray(j.formats) ? j.formats : [], out = {};
  for (const p of presets.presets) {
    if (p.height && !qualities.some((q) => q.height === p.height)) continue;
    const chosen = chosenFormats(p, formats);
    const sizes = chosen?.map((f) => formatBytes(f, j.duration));
    if (sizes && sizes.every((n) => n !== null)) out[p.id] = Math.round(sizes.reduce((x, y) => x + y, 0));
  }
  return out;
}

// ---- Sites and duplicates
const splitLink = (url) => {
  const [, rest] = url.match(/^https?:\/\/(.*)$/is) ?? [];
  if (rest === undefined) return null;
  const [beforeHash] = rest.split("#");
  const q = beforeHash.indexOf("?");
  const main = q < 0 ? beforeHash : beforeHash.slice(0, q), query = q < 0 ? "" : beforeHash.slice(q + 1);
  const slash = main.indexOf("/");
  const host = (slash < 0 ? main : main.slice(0, slash)).toLowerCase().replace(/:\d+$/, "");
  return { host, path: slash < 0 ? "" : main.slice(slash), query: query.split("&").filter(Boolean) };
};
function siteOf(url) {
  const host = splitLink(url)?.host;
  if (!host) return null;
  return sites.popular.find((s) => s.hosts.some((h) => host === h || host.endsWith("." + h)))?.name ?? null;
}
// The best icon a page names. See shared/icons.md.
function pageIcon(html) {
  const attribute = (tag, name) => {
    const m = tag.match(new RegExp(`\\s${name}\\s*=\\s*(?:"([^"]*)"|'([^']*)'|([^\\s>]+))`, "i"));
    return m ? (m[1] ?? m[2] ?? m[3]) : null;
  };
  let best = null;
  for (const [tag] of html.matchAll(/<link\b[^>]*>/gi)) {
    const rel = (attribute(tag, "rel") ?? "").toLowerCase().split(/\s+/);
    const touch = rel.includes("apple-touch-icon") || rel.includes("apple-touch-icon-precomposed");
    const href = attribute(tag, "href")?.replaceAll("&amp;", "&");
    if (!href || !(touch || rel.includes("icon"))) continue;
    if (/svg/i.test(attribute(tag, "type") ?? "") || /\.svg(\?|$)/i.test(href)) continue;
    if (/^[a-z][a-z0-9+.-]*:/i.test(href) && !/^https:/i.test(href)) continue;
    const sizes = [...(attribute(tag, "sizes") ?? "").matchAll(/(\d+)x\d+/gi)].map((m) => Number(m[1]));
    const size = sizes.length ? Math.max(...sizes) : touch ? 180 : 16;
    const better = best === null || (best.size < 64 ? size > best.size : size >= 64 && size < best.size);
    if (better) best = { href, size };
  }
  return best?.href ?? null;
}
// The same video, however its link is written.
const TRACKING = ["si", "feature", "fbclid", "gclid", "igsh", "igshid", "ref", "ref_src"];
function videoKey(url) {
  const u = splitLink(url);
  if (!u) return url;
  const host = u.host.replace(/^(www|m|mobile|music)\./, "");
  const parts = u.path.split("/").filter(Boolean);
  if (host === "youtu.be" && parts[0]) return "youtube:" + parts[0];
  if (host === "youtube.com" || host === "youtube-nocookie.com") {
    const v = u.query.find((p) => p.startsWith("v="))?.slice(2);
    if (v) return "youtube:" + v;
    if (["shorts", "live", "embed", "v"].includes(parts[0]) && parts[1]) return "youtube:" + parts[1];
  }
  const query = u.query.filter((p) => { const name = p.split("=")[0].toLowerCase(); return !name.startsWith("utm_") && !TRACKING.includes(name); });
  return host + (parts.length ? "/" + parts.join("/") : "") + (query.length ? "?" + query.join("&") : "");
}
// What was saved, or is about to be: "1080|mp4|*60-150". Quality is the height when it's known, else empty.
function versionText(presetId, height, container, start, end) {
  const p = presets.presets.find((x) => x.id === presetId);
  const section = sectionSpec(start, end);
  const audio = p?.kind === "audio";
  const quality = audio || presetId === "video-compat" ? "" : p?.height ?? height ?? "";
  return [quality, audio ? "" : container === "mkv" ? "mkv" : "mp4", section === "invalid" || !section ? "" : section].join("|");
}
// Downloads saved before versions were recorded: work it out from the preset and the file's type.
function savedVersion(row) {
  return row.version || versionText(row.preset, null, /\.mkv$/i.test(row.path) ? "mkv" : "mp4", "", "");
}
function sameVersion(presetA, a, presetB, b) {
  const [qa, ca, pa] = a.split("|"), [qb, cb, pb] = b.split("|");
  if (ca !== cb || pa !== pb) return false;
  return qa && qb ? qa === qb : presetA === presetB;
}
function versionTag(presetId, version) {
  const p = presets.presets.find((x) => x.id === presetId);
  if (p?.kind === "audio") return presetId.replace("audio-", "").toUpperCase();
  const q = Number(version.split("|")[0]);
  if (!q) return "";
  return q >= 4320 ? "8K" : q >= 2160 ? "4K" : q + "p";
}
// An ending that no file in the folder has yet: " (720p)", then " (2)", " (3)" and so on.
function freeSuffix(names, stem, tag) {
  const taken = names.map((n) => n.toLowerCase());
  // The file may be a copy itself: beside "Clip (2)", the next one is "Clip (3)".
  const stems = [stem, stem.replace(/ \((\d+p?|[48]K|[A-Z0-9]{3,4})\)$/, "")];
  const free = (s) => !taken.some((n) => stems.some((t) => n.startsWith((t + s + ".").toLowerCase())));
  if (tag && free(` (${tag})`)) return ` (${tag})`;
  let n = 2;
  while (!free(` (${n})`)) n++;
  return ` (${n})`;
}
function withSuffix(template, suffix) {
  const t = safeTemplate(template), at = t.lastIndexOf(".%(ext)s");
  return at < 0 ? t + suffix : t.slice(0, at) + suffix + t.slice(at);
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
for (const c of args.sections) check(sectionSpec(c.start, c.end) === c.expect, `section ${c.start}–${c.end} → ${sectionSpec(c.start, c.end)}`);
for (const c of args.subtitleLanguages) check(cleanLanguages(c.input) === c.expect, `languages ${JSON.stringify(c.input)} → ${cleanLanguages(c.input)}`);
for (const c of args.speedLimits) check(cleanSpeed(c.input) === c.expect, `speed ${JSON.stringify(c.input)} → ${cleanSpeed(c.input)}`);
for (const c of args.proxies) check(cleanProxy(c.input) === c.expect, `proxy ${JSON.stringify(c.input)} → ${cleanProxy(c.input)}`);
for (const c of load("shared/tests/info-cases.json").cases) {
  // qualities, audioKbps and sizes are checked only where a case lists them.
  const got = parseInfo(c.json);
  for (const k of ["qualities", "audioKbps", "sizes"]) if (!(k in c.expect)) delete got[k];
  check(same(got, c.expect), `info: ${c.name}\n  got ${JSON.stringify(got)}`);
}
const dup = load("shared/tests/duplicate-cases.json");
for (const c of dup.sites) check(siteOf(c.url) === c.site, `site of ${c.url} → ${siteOf(c.url)}`);
for (const c of load("shared/tests/icon-cases.json").cases) check(pageIcon(c.html) === c.icon, `icon: ${c.name} → ${pageIcon(c.html)}`);
for (const c of dup.videoKeys) check(videoKey(c.url) === c.key, `video key of ${c.url} → ${videoKey(c.url)}`);
for (const c of dup.versions) {
  const got = versionText(c.preset, c.height, c.container, c.start, c.end);
  check(got === c.version, `version of ${c.preset} → ${got}`);
  check(versionTag(c.preset, got) === c.tag, `tag of ${c.preset} → ${versionTag(c.preset, got)}`);
}
for (const c of dup.same) check(sameVersion(c.saved.preset, savedVersion(c.saved), c.wanted.preset, c.wanted.version) === c.same, `same version: ${c.name}`);
for (const c of dup.suffixes) check(freeSuffix(c.names, c.stem, c.tag) === c.suffix, `suffix for ${c.stem} → ${freeSuffix(c.names, c.stem, c.tag)}`);
for (const c of dup.templates) check(withSuffix(c.template, c.suffix) === c.expect, `template ${c.template} → ${withSuffix(c.template, c.suffix)}`);

if (failures) { console.error(`${failures} check(s) failed`); process.exit(1); }
console.log("✓ shared/ is consistent and every case passes");
