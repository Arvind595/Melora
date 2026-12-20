import { releaseGroupCover } from './coverart'
import { formatDuration, yearOf } from './format'
import { resolveLinks, type LinkSettings, type ResolvedLink } from './services'
import { TYPE_LABEL, musicBrainzUrl, type CollectionItem } from './types'

/**
 * Turns a set (or any group of saved items) into files other apps understand:
 * playlist files (M3U, XSPF, JSPF), a page of links, or plain lines.
 */

export type ExportFormat = 'm3u' | 'xspf' | 'jspf' | 'html' | 'links' | 'text' | 'csv' | 'backup'

export interface ExportMeta {
  name: string
  description?: string
  /** Service whose links go into playlist files and link lists. */
  serviceId: string
  settings: LinkSettings
}

type Song = Extract<CollectionItem, { type: 'recording' }>

export function songsOnly(items: CollectionItem[]): Song[] {
  return items.filter((i): i is Song => i.type === 'recording')
}

function linkFor(item: CollectionItem, meta: ExportMeta): ResolvedLink | undefined {
  const links = resolveLinks(item, { ...meta.settings, preferDesktopApp: false })
  return links.find((l) => l.serviceId === meta.serviceId) ?? links[0]
}

function displayName(item: CollectionItem): string {
  return item.type === 'artist' ? item.title : `${item.artistCredit} - ${item.title}`
}

export function escapeXml(value: string): string {
  return value
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;')
}

/** Extended M3U. Each entry points at the chosen service (direct link or search). */
export function toM3U(items: CollectionItem[], meta: ExportMeta): string {
  const lines = ['#EXTM3U', `#PLAYLIST:${meta.name.replace(/[\r\n]+/g, ' ')}`]
  for (const song of songsOnly(items)) {
    const seconds = song.lengthMs ? Math.round(song.lengthMs / 1000) : -1
    lines.push(`#EXTINF:${seconds},${displayName(song).replace(/[\r\n]+/g, ' ')}`)
    lines.push(linkFor(song, meta)?.url ?? musicBrainzUrl('recording', song.mbid))
  }
  return `${lines.join('\n')}\n`
}

/** XSPF: imported by Soundiiz, VLC and many players. Carries MusicBrainz ids. */
export function toXSPF(items: CollectionItem[], meta: ExportMeta, now = new Date()): string {
  const tracks = songsOnly(items).map((song) => {
    const link = linkFor(song, meta)
    const parts = [
      link ? `      <location>${escapeXml(link.url)}</location>` : '',
      `      <identifier>${escapeXml(musicBrainzUrl('recording', song.mbid))}</identifier>`,
      `      <title>${escapeXml(song.title)}</title>`,
      `      <creator>${escapeXml(song.artistCredit)}</creator>`,
      song.album ? `      <album>${escapeXml(song.album)}</album>` : '',
      song.lengthMs ? `      <duration>${Math.round(song.lengthMs)}</duration>` : '',
    ].filter(Boolean)
    return `    <track>\n${parts.join('\n')}\n    </track>`
  })
  return [
    '<?xml version="1.0" encoding="UTF-8"?>',
    '<playlist version="1" xmlns="http://xspf.org/ns/0/">',
    `  <title>${escapeXml(meta.name)}</title>`,
    '  <creator>Melora</creator>',
    meta.description ? `  <annotation>${escapeXml(meta.description)}</annotation>` : '',
    `  <date>${now.toISOString()}</date>`,
    '  <trackList>',
    ...tracks,
    '  </trackList>',
    '</playlist>',
    '',
  ]
    .filter((l) => l !== '')
    .join('\n')
}

/** JSPF with MusicBrainz identifiers, the format ListenBrainz playlists use. */
export function toJSPF(items: CollectionItem[], meta: ExportMeta, now = new Date()): string {
  const playlist = {
    playlist: {
      title: meta.name,
      creator: 'Melora',
      ...(meta.description ? { annotation: meta.description } : {}),
      date: now.toISOString(),
      track: songsOnly(items).map((song) => ({
        title: song.title,
        creator: song.artistCredit,
        ...(song.album ? { album: song.album } : {}),
        ...(song.lengthMs ? { duration: Math.round(song.lengthMs) } : {}),
        identifier: [musicBrainzUrl('recording', song.mbid)],
      })),
    },
  }
  return `${JSON.stringify(playlist, null, 2)}\n`
}

/** "Artist - Title" and the link underneath, one item per paragraph. */
export function toLinkList(items: CollectionItem[], meta: ExportMeta): string {
  const blocks = items.map((item) => {
    const link = linkFor(item, meta)
    return `${displayName(item)}\n${link?.url ?? musicBrainzUrl(item.type, item.mbid)}`
  })
  return `${meta.name}\n\n${blocks.join('\n\n')}\n`
}

function coverFor(item: CollectionItem): string | undefined {
  if (item.type === 'artist') return item.imageUrl
  const group = item.type === 'release-group' ? item.mbid : item.albumMbid
  return group ? releaseGroupCover(group, 250) : undefined
}

/**
 * A single self-contained web page: every item with a button for each of
 * your music services. Open it on any device or send it to a friend.
 */
export function toLinksPage(items: CollectionItem[], meta: ExportMeta, now = new Date()): string {
  const rows = items
    .map((item) => {
      const links = resolveLinks(item, { ...meta.settings, preferDesktopApp: false })
      const year = item.type === 'artist' ? yearOf(item.lifeSpan?.begin) : yearOf(item.date)
      const sub =
        item.type === 'artist'
          ? TYPE_LABEL.artist.one
          : [
              item.artistCredit,
              item.type === 'recording' ? item.album : TYPE_LABEL['release-group'].one,
              year,
            ]
              .filter(Boolean)
              .join(', ')
      const cover = coverFor(item)
      const art = cover
        ? `<img src="${escapeXml(cover)}" alt="" loading="lazy" onerror="this.remove()">`
        : ''
      const buttons = links
        .map(
          (l) =>
            `<a class="svc" href="${escapeXml(l.url)}" target="_blank" rel="noopener noreferrer" style="--c:${l.color}">${escapeXml(l.name)}${l.exact ? '' : ' <small>search</small>'}</a>`,
        )
        .join('')
      const length =
        item.type === 'recording' && item.lengthMs
          ? `<span class="len">${formatDuration(item.lengthMs)}</span>`
          : ''
      return `<li><div class="art${item.type === 'artist' ? ' round' : ''}">${art}</div><div class="text"><a class="title" href="${escapeXml(musicBrainzUrl(item.type, item.mbid))}" target="_blank" rel="noopener noreferrer">${escapeXml(item.title)}</a><span class="sub">${escapeXml(sub)}</span>${length}<div class="svcs">${buttons}</div></div></li>`
    })
    .join('\n')
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${escapeXml(meta.name)}</title>
<style>
:root{color-scheme:light dark;--bg:#eceef2;--card:#fff;--ink:#1c1724;--ink2:#5d576a;--line:#dcdfe6}
@media (prefers-color-scheme:dark){:root{--bg:#141118;--card:#1c1921;--ink:#f2eff6;--ink2:#a9a2b5;--line:#322d3a}}
*{box-sizing:border-box}body{margin:0;font:15px/1.5 system-ui,-apple-system,"Segoe UI",sans-serif;background:var(--bg);color:var(--ink)}
main{max-width:860px;margin:0 auto;padding:32px 20px 64px}
h1{font-size:44px;line-height:1;margin:0 0 8px;font-weight:900;font-stretch:condensed;letter-spacing:-.01em}
p{color:var(--ink2);margin:0 0 24px}
ul{list-style:none;margin:0;padding:0;display:flex;flex-direction:column;gap:10px}
li{display:flex;gap:14px;padding:12px;background:var(--card);border:1px solid var(--line);border-radius:10px}
.art{width:64px;height:64px;flex:none;border-radius:4px;overflow:hidden;background:linear-gradient(135deg,#ff48b0,#0078bf)}
.art.round{border-radius:50%}.art img{width:100%;height:100%;object-fit:cover;display:block}
.text{display:flex;flex-direction:column;gap:2px;min-width:0}
.title{font-weight:700;color:inherit;text-decoration:none}.title:hover{text-decoration:underline}
.sub,.len{color:var(--ink2);font-size:13px}
.svcs{display:flex;flex-wrap:wrap;gap:6px;margin-top:8px}
.svc{font-size:13px;font-weight:600;padding:4px 10px;border-radius:999px;border:1px solid var(--line);color:inherit;text-decoration:none;box-shadow:inset 4px 0 0 var(--c)}
.svc:hover{border-color:var(--c)}.svc small{color:var(--ink2);font-weight:500}
footer{margin-top:28px;color:var(--ink2);font-size:13px}
</style>
</head>
<body>
<main>
<h1>${escapeXml(meta.name)}</h1>
<p>${escapeXml(meta.description || `${items.length} ${items.length === 1 ? 'item' : 'items'}`)}</p>
<ul>
${rows}
</ul>
<footer>Made with Melora on ${now.toISOString().slice(0, 10)}. Music data from MusicBrainz.</footer>
</main>
</body>
</html>
`
}

/** File name safe for every OS, keeping letters of any language. */
export function safeFileName(name: string, fallback = 'melora-set'): string {
  const clean = name
    .replace(/[^\p{L}\p{M}\p{N} ._-]+/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, 60)
  return clean || fallback
}
