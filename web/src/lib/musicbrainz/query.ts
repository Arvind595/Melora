import { parseSmartQuery } from '../text'

/** Builds MusicBrainz (Lucene) search queries from what the user typed. */

const LUCENE_SPECIAL = /[+\-&|!(){}[\]^"~*?:\\/]/g

export function escapeLucene(value: string): string {
  return value
    .replace(LUCENE_SPECIAL, (c) => `\\${c}`)
    .replace(/\b(AND|OR|NOT)\b/g, (w) => w.toLowerCase())
}

function fieldGroup(field: string, value: string): string {
  return `${field}:(${escapeLucene(value.trim().replace(/\s+/g, ' '))})`
}

export type SearchKind = 'recording' | 'release-group' | 'artist'

export interface BuiltQuery {
  query: string
  /**
   * dismax=true makes MusicBrainz treat the text like its website's simple
   * search (special characters are escaped for us). Field queries need it off.
   */
  dismax: boolean
  /** How the input was understood, for the "Searching for ..." hint. */
  title?: string
  artist?: string
}

export interface QueryOptions {
  /** Explicit artist filter from the advanced options. */
  artist?: string
}

export function buildSearchQuery(
  kind: SearchKind,
  input: string,
  options: QueryOptions = {},
): BuiltQuery {
  const smart = parseSmartQuery(input)
  const explicitArtist = options.artist?.trim()

  if (kind === 'artist') {
    // "Queen - Bohemian Rhapsody" in the artist tab means "Queen".
    const name = explicitArtist || smart.artist || smart.text
    return { query: name, dismax: true }
  }

  const artist = explicitArtist || smart.artist
  const title = explicitArtist ? smart.text : (smart.title ?? smart.text)
  const titleField = kind === 'recording' ? 'recording' : 'releasegroup'

  if (artist && title) {
    return {
      query: `${fieldGroup(titleField, title)} AND ${fieldGroup('artist', artist)}`,
      dismax: false,
      title,
      artist,
    }
  }
  if (artist && !title) {
    return { query: fieldGroup('artist', artist), dismax: false, artist }
  }
  return { query: smart.text, dismax: true }
}

/** Fallback used when a dismax search finds nothing. */
export function buildPlainQuery(input: string): string {
  return escapeLucene(input.trim())
}

/** Query used to match one pasted line during bulk import. */
export function buildMatchQuery(kind: SearchKind, title: string, artist?: string): string {
  if (kind === 'artist') return fieldGroup('artist', title)
  const titleField = kind === 'recording' ? 'recording' : 'releasegroup'
  return artist
    ? `${fieldGroup(titleField, title)} AND ${fieldGroup('artist', artist)}`
    : fieldGroup(titleField, title)
}
