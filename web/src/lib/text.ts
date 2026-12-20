/** Text utilities for matching search input against music metadata. */

/**
 * Lower-cases, strips Latin diacritics and punctuation, and collapses spaces.
 * Combining marks of other scripts (Tamil, Devanagari, ...) are kept so
 * non-Latin titles still match.
 */
export function normalize(value: string): string {
  return value
    .normalize('NFKD')
    .replace(/[̀-ͯ]/g, '')
    .toLowerCase()
    .replace(/[’'`]/g, '')
    .replace(/&/g, ' and ')
    .replace(/[^\p{L}\p{M}\p{N}]+/gu, ' ')
    .trim()
}

export function tokens(value: string): string[] {
  const n = normalize(value)
  return n ? n.split(' ') : []
}

/** True when every word of `query` occurs somewhere in `haystack`. */
export function matchesQuery(haystack: string, query: string): boolean {
  const words = tokens(query)
  if (words.length === 0) return true
  const h = normalize(haystack)
  return words.every((w) => h.includes(w))
}

function bigrams(value: string): Map<string, number> {
  const map = new Map<string, number>()
  for (let i = 0; i < value.length - 1; i++) {
    const g = value.slice(i, i + 2)
    map.set(g, (map.get(g) ?? 0) + 1)
  }
  return map
}

/** Sørensen–Dice similarity of two strings after normalisation (0..1). */
export function similarity(a: string, b: string): number {
  const x = normalize(a).replace(/ /g, '')
  const y = normalize(b).replace(/ /g, '')
  if (!x || !y) return 0
  if (x === y) return 1
  if (x.length < 2 || y.length < 2) return 0
  const bx = bigrams(x)
  const by = bigrams(y)
  let overlap = 0
  for (const [g, count] of bx) overlap += Math.min(count, by.get(g) ?? 0)
  return (2 * overlap) / (x.length - 1 + (y.length - 1))
}

const VERSION_HINT =
  /\b(remaster(ed)?|live|version|edit|mix|mono|stereo|demo|acoustic|instrumental|bonus|deluxe|explicit|clean)\b/i

/**
 * Removes edition noise from a title for grouping duplicates:
 * "Song (Remastered 2011)" and "Song - 2011 Remaster" both become "Song".
 */
export function baseTitle(title: string): string {
  let t = title.replace(/\s*[([][^)\]]*[)\]]\s*/g, (m) => (VERSION_HINT.test(m) ? ' ' : m))
  t = t.replace(/\s+[-–—]\s+[^-–—]*$/u, (m) => (VERSION_HINT.test(m) ? '' : m))
  return t.trim()
}

export interface SmartQuery {
  /** The trimmed raw input. */
  text: string
  /** Set when the input looked like "Artist - Title". */
  artist?: string
  title?: string
}

/** Recognises "Artist - Title" so the search can match both fields. */
export function parseSmartQuery(input: string): SmartQuery {
  const text = input.trim().replace(/\s+/g, ' ')
  const parts = text.split(/\s+[-–—]\s+/u)
  if (parts.length === 2 && parts[0] && parts[1]) {
    return { text, artist: parts[0].trim(), title: parts[1].trim() }
  }
  return { text }
}

export interface ParsedLine {
  raw: string
  title: string
  artist?: string
}

export type LineOrder = 'artist-title' | 'title-artist'

/**
 * Parses pasted text (one song per line) into title/artist pairs.
 * Understands "Artist - Title", tab-separated columns, numbered lists,
 * bullet points and trailing durations like "(3:45)".
 */
export function parseImportText(
  text: string,
  order: LineOrder | 'artist-only' = 'artist-title',
): ParsedLine[] {
  const out: ParsedLine[] = []
  for (const rawLine of text.split(/\r?\n/)) {
    const raw = rawLine.trim()
    if (!raw || raw.startsWith('#') || raw.startsWith('//')) continue
    const entry = raw
      .replace(/^\d{1,3}[.)]\s+/, '')
      .replace(/^[-*•]\s+/, '')
      .trim()
    if (order === 'artist-only') {
      if (entry) out.push({ raw, title: entry })
      continue
    }
    const line = entry.replace(/\s*[([]?\b\d{1,2}:\d{2}\b[)\]]?\s*$/, '').trim()
    if (!line) continue
    let parts: string[] | undefined
    if (line.includes('\t'))
      parts = line
        .split('\t')
        .map((p) => p.trim())
        .filter(Boolean)
    else {
      const dash = line.split(/\s+[-–—]\s+/u)
      if (dash.length >= 2) parts = [dash[0], dash.slice(1).join(' - ')]
    }
    if (parts && parts.length >= 2) {
      const [first, second] = parts
      out.push(
        order === 'artist-title'
          ? { raw, artist: first, title: second }
          : { raw, title: first, artist: second },
      )
    } else {
      out.push({ raw, title: line })
    }
  }
  return out
}

/** Simple, stable id that also works outside secure contexts (plain http on a LAN). */
export function makeId(prefix = ''): string {
  const c = globalThis.crypto
  if (c && typeof c.randomUUID === 'function') {
    try {
      return prefix + c.randomUUID()
    } catch {
      // randomUUID throws outside secure contexts in some browsers
    }
  }
  return `${prefix}${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`
}
