'use strict';

const repository = 'Arvind595/Melora';
const $ = (selector, from = document) => from.querySelector(selector);

// ------------------------------------------------------------------ sleeves
// The same drawn sleeves as in the app: lib/ui/widgets/sleeve_art.dart.

const inks = [
  ['#ffe800', '#ff48b0'], ['#82d8d5', '#3d5588'], ['#ff6c2f', '#3d5588'], ['#ff48b0', '#0078bf'],
  ['#ffb511', '#914e72'], ['#f15060', '#00838a'], ['#ffe800', '#0078bf'], ['#82d8d5', '#ff48b0'],
  ['#ff6c2f', '#00838a'], ['#ffb511', '#3d5588'], ['#ff48b0', '#765ba7'], ['#00a95c', '#3d5588'],
];
const paper = '#f6f4ef';

function hashOf(text) {
  let hash = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) hash = Math.imul(hash ^ text.charCodeAt(i), 0x01000193) >>> 0;
  return hash;
}

function monogram(title) {
  const words = title.replace(/[([{].*?[)\]}]/g, ' ').split(/\s+/)
    .map((w) => w.replace(/^[^\p{L}\p{N}]+/u, '')).filter(Boolean);
  const main = words.length > 1 && /^(the|a|an)$/i.test(words[0]) ? words.slice(1) : words;
  return main.slice(0, 2).map((w) => [...w][0]).join('').toUpperCase() || '♪';
}

function drawSleeve(canvas, seed, title) {
  const g = canvas.getContext('2d'), scale = canvas.width / 100;
  const hash = hashOf(seed), [a, b] = inks[hash % inks.length];
  const letters = monogram(title), size = letters.length > 1 ? 46 : 58;
  const shift = ((hash >>> 12) % 30) - 15;
  g.setTransform(scale, 0, 0, scale, 0, 0);
  g.globalCompositeOperation = 'source-over';
  const box = (color, x, y, w, h) => { g.fillStyle = color; g.fillRect(x, y, w, h); };
  const over = (draw) => { g.globalCompositeOperation = 'multiply'; draw(); g.globalCompositeOperation = 'source-over'; };
  const dots = (alpha, fade) => over(() => {
    g.fillStyle = b;
    for (let i = -30; i < 40; i++) for (let j = -30; j < 40; j++) {
      const x = i * 4.2 * Math.cos(Math.PI / 6) - j * 4.2 * 0.5, y = i * 4.2 * 0.5 + j * 4.2 * Math.cos(Math.PI / 6);
      if (x < -2 || x > 102 || y < -2 || y > 102) continue;
      g.globalAlpha = alpha * (fade ? Math.min(1, Math.max(0, (x + y) / 200)) : 1);
      g.beginPath(); g.arc(x, y, 1.15, 0, 7); g.fill();
    }
    g.globalAlpha = 1;
  });
  const write = (text, x, y, s) => over(() => {
    g.fillStyle = b; g.font = `850 ${s}px Archivo, sans-serif`;
    if ('fontStretch' in g) g.fontStretch = 'extra-condensed';
    g.fillText(text, x, y);
  });
  switch ((hash >>> 8) % 4) {
    case 0: {
      box(a, 0, 0, 100, 100); dots(1, true);
      const x = 68 + shift / 3;
      over(() => { g.fillStyle = b; g.beginPath(); g.arc(x, 66, 40, 0, 7); g.fill(); });
      g.strokeStyle = a; g.lineWidth = 0.8; g.globalAlpha = 0.35;
      for (const r of [33, 26, 19]) { g.beginPath(); g.arc(x, 66, r, 0, 7); g.stroke(); }
      g.globalAlpha = 1; g.fillStyle = paper; g.beginPath(); g.arc(x, 66, 9, 0, 7); g.fill();
      write(letters, 8, 40, size);
      break;
    }
    case 1:
      box(paper, 0, 0, 100, 100);
      g.fillStyle = a; g.beginPath(); g.moveTo(0, 60 + shift); g.lineTo(100, 30 + shift); g.lineTo(100, 100); g.lineTo(0, 100); g.fill();
      dots(0.55); write(letters, 7, 52, size);
      break;
    case 2:
      box(paper, 0, 0, 100, 100);
      for (let i = 0; i < 5; i++) box(a, 0, i * 22 - 4, 100, 11);
      over(() => { g.globalAlpha = 0.9; for (let i = 0; i < 3; i++) box(b, i * 36 - 6 + shift / 2, 0, 18, 100); g.globalAlpha = 1; });
      box(paper, 8, 58, 84, 34); write(letters, 12, 88, size * 0.62);
      break;
    default:
      box(a, 0, 0, 100, 100); write([...letters][0], -6 + shift / 3, 112, 128); dots(0.8, true);
  }
  return a;
}

// ------------------------------------------------------------------ the crate

const records = ['Blue hour', 'Night bus', 'Paper boats', 'Kitchen radio', 'Long way home', 'Monsoon', 'Second summer',
  'Velvet static', 'Harbour lights', 'Sundays', 'Tall grass'];

function buildCrate() {
  const crate = $('#crate');
  let front = Math.floor(records.length / 2), turn = 0;
  const cards = records.map((title) => {
    const card = document.createElement('div'), disc = document.createElement('i'), art = document.createElement('canvas');
    art.width = art.height = 660;
    disc.className = 'disc';
    card.style.setProperty('--label', drawSleeve(art, 'melora ' + title, title));
    card.append(disc, art);
    crate.append(card);
    return card;
  });
  const place = () => cards.forEach((card, i) => {
    const off = i - front, near = Math.max(-1, Math.min(1, off)), side = card.offsetWidth;
    const x = near * side * 0.74 + (off - near) * side * 0.3 - (off === 0 ? side * 0.16 : 0);
    card.style.transform = `translate3d(${x}px, 0, ${-Math.abs(near) * side * 0.35}px) rotateY(${-near * 53}deg)`;
    card.style.zIndex = 50 - Math.abs(off);
    card.style.filter = `brightness(${1 - Math.min(0.55, Math.abs(off) * 0.24)})`;
    $('.disc', card).style.transform = off === 0 ? `translateX(37%) rotate(${turn}deg)` : 'none';
  });
  const show = (next) => {
    if (next < 0 || next >= cards.length || next === front) return;
    front = next; turn += 140; place();
  };
  crate.addEventListener('click', (event) => {
    const at = cards.findIndex((card) => card.contains(event.target));
    const middle = crate.getBoundingClientRect(); // a press beside the records also flicks on
    show(at >= 0 && at !== front ? at : front + (event.clientX < middle.left + middle.width / 2 ? -1 : 1));
  });
  let from = null;
  crate.addEventListener('pointerdown', (e) => { from = e.clientX; });
  addEventListener('pointerup', (e) => {
    if (from !== null && Math.abs(e.clientX - from) > 44) show(front + (e.clientX < from ? 1 : -1));
    from = null;
  });
  addEventListener('resize', place);
  place();
}

// ------------------------------------------------------------------ releases

const system = /android/i.test(navigator.userAgent) ? 'android' : /windows/i.test(navigator.userAgent) ? 'windows' : null;
const kinds = [
  ['android', /-arm64-v8a\.apk$/, 'For almost every phone'],
  ['android', /-armeabi-v7a\.apk$/, 'For older 32-bit phones'],
  ['android', /-x86_64\.apk$/, 'For Chromebooks and emulators'],
  ['windows', /-windows-setup\.exe$/, 'Setup'],
  ['windows', /-windows-portable\.zip$/, 'Portable, without updates'],
];
let releases = null;

function showRelease() {
  const beta = $('input[name=channel]:checked').value === 'beta';
  const release = releases?.find((r) => !r.draft && /^v\d/.test(r.tag_name) && (beta || !r.prerelease));
  for (const card of document.querySelectorAll('.files article')) {
    card.classList.toggle('mine', card.dataset.system === system);
    $('ul', card).replaceChildren(...kinds.filter(([to]) => to === card.dataset.system).flatMap(([, name, label]) => {
      const file = release?.assets.find((a) => name.test(a.name));
      if (!file) return [];
      const item = document.createElement('li'), link = document.createElement('a'), size = document.createElement('small');
      link.href = file.browser_download_url;
      link.textContent = label;
      size.textContent = `${Math.round(file.size / 1048576)} MB`;
      link.append(size); item.append(link);
      return [item];
    }));
  }
  const notes = $('#notes');
  notes.hidden = !release?.body;
  if (!release) {
    $('#release').textContent = releases === null
      ? 'GitHub can’t be reached right now. All versions are on the releases page there.'
      : beta || releases.length === 0
        ? 'There is no version to download here yet. The source code is on GitHub.'
        : 'There is no finished version yet. Have a look at the beta channel.';
    return;
  }
  const day = new Date(release.published_at).toLocaleDateString('en', { day: 'numeric', month: 'long', year: 'numeric' });
  $('#release').textContent = `${release.name || release.tag_name}, from ${day}${release.prerelease ? '. A beta, so expect a rough edge or two.' : ''}`;
  $('div', notes).replaceChildren(...release.body.replace(/<!--[^]*?-->/g, '').split('\n').filter((l) => l.trim()).map((line) => {
    const [, mark, text] = /^\s*(#{1,6}|[-*+])?\s*(.*)$/.exec(line);
    const part = document.createElement(!mark ? 'p' : mark[0] === '#' ? 'h3' : 'li');
    part.textContent = text.replace(/\[([^\]]*)\]\([^)]*\)/g, '$1').replace(/(\*\*|__|`)(.+?)\1/g, '$2');
    return part;
  }));
}

async function loadReleases() {
  try {
    const answer = await fetch(`https://api.github.com/repos/${repository}/releases?per_page=30`);
    if (answer.ok) releases = await answer.json();
  } catch { /* said on the page */ }
  showRelease();
}

// ------------------------------------------------------------------ shared sets
// What a code holds is read here, in the browser: lib/share/share_code.dart.

const titleKinds = { movie: 'Movie', tv: 'TV show' };

/** What the id of a movie or show stands for: lib/models/title_ids.dart. Nothing for the ids of music. */
function titleAt(type, id) {
  const [, place, digits] = /^0{8}-000(\d)-8000-8000-(\d{12})$/.exec(id) ?? [];
  const number = Number(digits), tt = `tt${String(number).padStart(7, '0')}`;
  return [
    { from: 'IMDb', page: `https://www.imdb.com/title/${tt}/`, claim: `P345 "${tt}"`, tvmaze: `lookup/shows?imdb=${tt}` },
    { from: 'TMDB', page: `https://www.themoviedb.org/${type}/${number}`, claim: `${type === 'tv' ? 'P4983' : 'P4947'} "${number}"` },
    { from: 'TVmaze', page: `https://www.tvmaze.com/shows/${number}`, claim: `P8600 "${number}"`, tvmaze: `shows/${number}` },
    { from: 'Wikidata', page: `https://www.wikidata.org/wiki/Q${number}`, wikidata: `Q${number}` },
  ][place - 1];
}

function fromBase32(text) {
  const out = [];
  let buffer = 0, bits = 0;
  for (const c of text) {
    const value = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'.indexOf(c);
    if (value < 0) throw new Error('not a code');
    buffer = ((buffer << 5) | value) & 0xffff; bits += 5;
    if (bits >= 8) { bits -= 8; out.push((buffer >> bits) & 255); }
  }
  return new Uint8Array(out);
}

async function readShared(text) {
  const bytes = fromBase32(text), length = (bytes[0] << 16) | (bytes[1] << 8) | bytes[2];
  const stream = new Blob([bytes.slice(3, 3 + length)]).stream().pipeThrough(new DecompressionStream('deflate-raw'));
  const json = JSON.parse(await new Response(stream).text());
  const types = { r: 'recording', g: 'release-group', a: 'artist', f: 'movie', t: 'tv' }, own = [...(json.m ?? [])], items = [];
  let at = 3 + length;
  for (const [, letter, count] of json.i.matchAll(/([a-zA-Z])(\d*)/g)) {
    const type = types[letter.toLowerCase()], kind = titleKinds[type];
    for (let i = 0; i < Number(count || 1); i++) {
      if (letter !== letter.toLowerCase()) {
        const [title, by, , seconds] = own.shift();
        items.push({ type: kind && type, title, by: by || kind, seconds });
      } else {
        const hex = [...bytes.slice(at, at += 16)].map((b) => b.toString(16).padStart(2, '0')).join('');
        const id = hex.replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, '$1-$2-$3-$4-$5');
        items.push({ type, id, ...titleAt(type, id) });
      }
    }
  }
  return { title: json.n, about: json.d ?? '', color: json.c, items };
}

/** Looks up names for everything that came as an id, up to 100 at a time. */
async function addNames(items) {
  const field = { recording: 'rid', 'release-group': 'rgid', artist: 'arid' };
  for (const type of Object.keys(field)) {
    const open = items.filter((i) => i.type === type).slice(0, 100);
    if (!open.length) continue;
    const query = `${field[type]}:(${open.map((i) => i.id).join(' OR ')})`;
    for (let attempt = 0; attempt < 5; attempt++) {
      const answer = await fetch(`https://musicbrainz.org/ws/2/${type}?fmt=json&limit=100&query=${encodeURIComponent(query)}`);
      if (answer.status === 503) { await new Promise((r) => setTimeout(r, 1300)); continue; }
      const rows = Object.values(await answer.json()).find(Array.isArray) ?? [];
      for (const item of open) {
        const row = rows.find((r) => r.id === item.id);
        if (!row) continue;
        item.title = row.title ?? row.name;
        item.by = (row['artist-credit'] ?? []).map((c) => c.name + (c.joinphrase ?? '')).join('');
        item.seconds = row.length ? Math.round(row.length / 1000) : null;
      }
      break;
    }
  }
}

/**
 * The same for movies and shows. Shows are asked for at TVmaze first, as in the app, and the rest at Wikidata.
 * Calls [refresh] whenever there are new names, so that a slow answer holds up nothing else.
 */
async function addTitles(items, refresh) {
  const ask = async (address) => {
    const answer = await fetch(address, { signal: AbortSignal.timeout(8000) });
    if (!answer.ok) throw new Error(answer.status);
    return answer.json();
  };
  const name = (item, title, year) => {
    if (title) Object.assign(item, { title, by: [titleKinds[item.type], year].filter(Boolean).join(', ') });
  };
  const nameFromWikidata = async (known) => {
    for (let at = 0; at < known.length; at += 50) {
      const some = known.slice(at, at + 50);
      const { entities } = await ask(`https://www.wikidata.org/w/api.php?${new URLSearchParams({
        action: 'wbgetentities', ids: some.map((i) => i.wikidata).join('|'), props: 'labels|descriptions', languages: 'en|mul', format: 'json', origin: '*',
      })}`);
      for (const item of some) {
        const { labels, descriptions } = entities[item.wikidata] ?? {};
        // "2010 film directed by Christopher Nolan".
        name(item, (labels?.en ?? labels?.mul)?.value, item.year ?? /\b(18|19|20)\d\d\b/.exec(descriptions?.en?.value)?.[0]);
      }
    }
    refresh();
  };
  // Those that came with the number of another database.
  const findInWikidata = async (some) => {
    // One list, and never an empty one: with other shapes the query service searches everything it has and gives up.
    if (!some.length) return;
    const list = some.map((item, n) => `(${n} wdt:${item.claim})`).join(' ');
    const query = `SELECT ?n ?item (MIN(YEAR(?day)) AS ?year) { VALUES (?n ?p ?v) { ${list} } ?item ?p ?v
      OPTIONAL { ?item wdt:P577|wdt:P580 ?day } } GROUP BY ?n ?item`;
    const { results } = await ask(`https://query.wikidata.org/sparql?${new URLSearchParams({ query, format: 'json' })}`);
    for (const { n, item, year } of results.bindings) {
      Object.assign(some[n.value], { wikidata: item.value.split('/').pop(), year: year?.value });
    }
    await nameFromWikidata(some.filter((i) => i.wikidata));
  };
  const unnamed = (type) => items.filter((i) => i.type === type && i.claim && !i.title);
  await Promise.allSettled([
    nameFromWikidata(items.filter((i) => i.wikidata)),
    findInWikidata(unnamed('movie')),
    Promise.allSettled(unnamed('tv').filter((i) => i.tvmaze).map(async (item) => {
      const show = await ask(`https://api.tvmaze.com/${item.tvmaze}`);
      name(item, show.name, show.premiered?.slice(0, 4));
    })).then(() => {
      refresh();
      return findInWikidata(unnamed('tv'));
    }),
  ]);
}

async function showShared() {
  const code = /^#M1([A-Z2-7]+)$/i.exec(location.hash)?.[1];
  const section = $('#shared');
  section.hidden = !code;
  if (!code) return;
  let music;
  try { music = await readShared(code.toUpperCase()); } catch { section.hidden = true; return; }
  $('#hero').hidden = true;
  $('#hero').style.display = 'none';
  document.title = `${music.title} in Melora`;
  $('#shared-title').textContent = music.title;
  $('#shared-about').textContent = music.about;
  const nouns = { recording: 'song', movie: 'movie', tv: 'TV show' }, many = music.items.length;
  const only = Object.keys(nouns).find((type) => music.items.every((i) => (i.type ?? 'recording') === type));
  $('#shared-count').textContent = `${many} ${nouns[only] ?? 'item'}${many === 1 ? '' : 's'}`;
  if (/^[0-9a-f]{6}$/i.test(music.color ?? '')) section.style.setProperty('--tint', `color-mix(in srgb, #${music.color} 42%, #111017)`);
  drawSleeve($('#shared-art'), music.title, music.title);
  // Android opens this in the app when it is installed, and stays here when not.
  if (system === 'android') {
    const back = encodeURIComponent(location.href.split('#')[0] + '#download');
    $('#shared-open').href = `intent://${location.host}${location.pathname}${location.hash}#Intent;scheme=https;package=com.arvind595.melora;S.browser_fallback_url=${back};end`;
    $('#shared-hint').hidden = true;
  } else {
    $('#shared-open').textContent = 'Get Melora';
  }
  $('#shared-copy').onclick = async (event) => {
    await navigator.clipboard.writeText(location.href);
    event.target.textContent = 'Copied';
  };
  const list = () => $('#shared-list').replaceChildren(...music.items.map((item) => {
    const row = document.createElement('li'), art = document.createElement('canvas');
    const words = document.createElement('span'), by = document.createElement('small'), time = document.createElement('time');
    // Without a name, "Movie on IMDb" still leads to the right page.
    const name = item.title ?? ([titleKinds[item.type], item.from].filter(Boolean).join(' on ') || '…');
    art.width = art.height = 132;
    drawSleeve(art, item.id ?? item.title, name);
    words.textContent = name;
    if (item.page) {
      const link = document.createElement('a');
      link.href = item.page;
      link.textContent = name;
      words.replaceChildren(link);
    }
    by.textContent = item.by ?? '';
    words.append(by);
    if (item.seconds) time.textContent = `${Math.floor(item.seconds / 60)}:${String(item.seconds % 60).padStart(2, '0')}`;
    row.append(art, words, time);
    return row;
  }));
  list();
  if (music.items.some((i) => i.page)) addTitles(music.items, list);
  try { await addNames(music.items); list(); } catch { /* the names stay out, the code still works in the app */ }
}

document.fonts.load('850 40px Archivo').finally(() => { buildCrate(); showShared(); });
addEventListener('hashchange', showShared);
for (const input of document.querySelectorAll('input[name=channel]')) input.addEventListener('change', showRelease);
if (system) $('#get').textContent = `Download for ${system === 'android' ? 'Android' : 'Windows'}`;
loadReleases();
