import { DAY, HOUR, cached } from '../cache'
import { RequestQueue, fetchJson, type ScheduleOptions } from '../http'
import { similarity } from '../text'
import type { AlbumEntity, ArtistEntity, MusicEntity, SongEntity } from '../types'
import { mapArtist, mapRecording, mapReleaseGroup, pickRelease } from './mappers'
import {
  buildMatchQuery,
  buildPlainQuery,
  buildSearchQuery,
  type BuiltQuery,
  type SearchKind,
} from './query'
import type {
  MbArtist,
  MbArtistSearch,
  MbRecording,
  MbRecordingSearch,
  MbRelease,
  MbReleaseGroup,
  MbReleaseGroupBrowse,
  MbReleaseGroupSearch,
} from './types'

const API_ROOT = 'https://musicbrainz.org/ws/2'

/**
 * MusicBrainz allows one request per second per client. Every call goes
 * through this queue, so the app never exceeds that, even with fast typing.
 */
export const mbQueue = new RequestQueue(1100)

const TTL = { search: 6 * HOUR, lookup: 3 * DAY, browse: DAY }

type Params = Record<string, string | number | undefined>

export type RequestOptions = ScheduleOptions

async function mbGet<T>(
  path: string,
  params: Params,
  ttl: number,
  options: RequestOptions = {},
): Promise<T> {
  const search = new URLSearchParams()
  for (const [k, v] of Object.entries(params)) {
    if (v !== undefined && v !== '') search.set(k, String(v))
  }
  search.set('fmt', 'json')
  const url = `${API_ROOT}/${path}?${search.toString()}`
  return cached(`mb:${url}`, ttl, () => fetchJson<T>(mbQueue, url, options))
}

export interface Page<T> {
  items: T[]
  total: number
  offset: number
  /** Offset for the next page, or undefined when this was the last page. */
  nextOffset?: number
  query: BuiltQuery
}

export interface SearchOptions extends RequestOptions {
  limit?: number
  offset?: number
  artist?: string
  /** Continue a previous page with its resolved query, including any fallback. */
  query?: BuiltQuery
}

function nextOffset(offset: number, received: number, total: number): number | undefined {
  const next = offset + received
  return received > 0 && next < total ? next : undefined
}

async function runSearch<R extends { count: number }>(
  kind: SearchKind,
  input: string,
  options: SearchOptions,
): Promise<{ data: R; query: BuiltQuery }> {
  const {
    limit = 25,
    offset = 0,
    artist,
    query = buildSearchQuery(kind, input, { artist }),
    ...request
  } = options
  const data = await mbGet<R>(
    kind,
    { query: query.query, dismax: query.dismax ? 'true' : undefined, limit, offset },
    TTL.search,
    request,
  )
  if (data.count === 0 && query.dismax && offset === 0) {
    // Some inputs (symbols, very short words) do better with the plain parser.
    const plain = buildPlainQuery(query.query)
    if (plain) {
      const retry = await mbGet<R>(kind, { query: plain, limit, offset }, TTL.search, request)
      return { data: retry, query: { query: plain, dismax: false } }
    }
  }
  return { data, query }
}

export async function searchSongs(
  input: string,
  options: SearchOptions = {},
): Promise<Page<SongEntity>> {
  const { data, query } = await runSearch<MbRecordingSearch>('recording', input, options)
  const offset = options.offset ?? 0
  const items = (data.recordings ?? []).map(mapRecording)
  return {
    items,
    total: data.count,
    offset,
    nextOffset: nextOffset(offset, items.length, data.count),
    query,
  }
}

export async function searchAlbums(
  input: string,
  options: SearchOptions = {},
): Promise<Page<AlbumEntity>> {
  const { data, query } = await runSearch<MbReleaseGroupSearch>('release-group', input, options)
  const offset = options.offset ?? 0
  const items = (data['release-groups'] ?? []).map(mapReleaseGroup)
  return {
    items,
    total: data.count,
    offset,
    nextOffset: nextOffset(offset, items.length, data.count),
    query,
  }
}

export async function searchArtists(
  input: string,
  options: SearchOptions = {},
): Promise<Page<ArtistEntity>> {
  const { data, query } = await runSearch<MbArtistSearch>('artist', input, options)
  const offset = options.offset ?? 0
  const items = (data.artists ?? []).map(mapArtist)
  return {
    items,
    total: data.count,
    offset,
    nextOffset: nextOffset(offset, items.length, data.count),
    query,
  }
}

// ---------------------------------------------------------------- lookups

export function getRecording(mbid: string, options: RequestOptions = {}): Promise<MbRecording> {
  return mbGet<MbRecording>(
    `recording/${mbid}`,
    { inc: 'artist-credits+releases+release-groups+isrcs+url-rels+genres+tags' },
    TTL.lookup,
    options,
  )
}

export function getReleaseGroup(
  mbid: string,
  options: RequestOptions = {},
): Promise<MbReleaseGroup> {
  return mbGet<MbReleaseGroup>(
    `release-group/${mbid}`,
    { inc: 'artist-credits+releases+genres+tags+url-rels' },
    TTL.lookup,
    options,
  )
}

export function getRelease(mbid: string, options: RequestOptions = {}): Promise<MbRelease> {
  return mbGet<MbRelease>(
    `release/${mbid}`,
    { inc: 'recordings+artist-credits+release-groups+url-rels+labels' },
    TTL.lookup,
    options,
  )
}

export function getArtist(mbid: string, options: RequestOptions = {}): Promise<MbArtist> {
  return mbGet<MbArtist>(
    `artist/${mbid}`,
    { inc: 'url-rels+genres+tags+aliases' },
    TTL.lookup,
    options,
  )
}

export async function browseArtistReleaseGroups(
  artistMbid: string,
  offset = 0,
  options: RequestOptions = {},
): Promise<{ items: AlbumEntity[]; total: number; nextOffset?: number }> {
  const limit = 100
  const data = await mbGet<MbReleaseGroupBrowse>(
    'release-group',
    { artist: artistMbid, limit, offset, inc: 'artist-credits' },
    TTL.browse,
    options,
  )
  const items = (data['release-groups'] ?? []).map(mapReleaseGroup)
  const total = data['release-group-count'] ?? items.length
  return { items, total, nextOffset: nextOffset(offset, items.length, total) }
}

/** Typed entity for any saved-item type, from a fresh lookup. */
export async function lookupEntity(
  type: MusicEntity['type'],
  mbid: string,
  options: RequestOptions = {},
): Promise<MusicEntity> {
  if (type === 'recording') return mapRecording(await getRecording(mbid, options))
  if (type === 'release-group') return mapReleaseGroup(await getReleaseGroup(mbid, options))
  return mapArtist(await getArtist(mbid, options))
}

/** The release used for an album's track list: official, earliest. */
export function preferredReleaseId(group: MbReleaseGroup): string | undefined {
  return pickRelease(group.releases)?.id
}

// ---------------------------------------------------------- bulk matching

export interface MatchCandidate<T extends MusicEntity = MusicEntity> {
  entity: T
  confidence: number
}

/**
 * Finds the best MusicBrainz match for one pasted line. Confidence blends
 * title and artist similarity so the import screen can flag weak matches.
 */
export async function matchLine(
  kind: SearchKind,
  title: string,
  artist: string | undefined,
  options: RequestOptions = {},
): Promise<MatchCandidate[]> {
  const query = buildMatchQuery(kind, title, artist)
  if (kind === 'artist') {
    const data = await mbGet<MbArtistSearch>('artist', { query, limit: 5 }, TTL.search, options)
    return (data.artists ?? [])
      .map(mapArtist)
      .map((entity) => ({ entity, confidence: similarity(entity.title, title) }))
      .sort((a, b) => b.confidence - a.confidence)
  }
  const score = (e: SongEntity | AlbumEntity) => {
    const t = similarity(e.title, title)
    if (!artist) return t
    return (
      t * 0.6 +
      Math.max(similarity(e.artistCredit, artist), similarity(e.artists[0]?.name ?? '', artist)) *
        0.4
    )
  }
  if (kind === 'recording') {
    const data = await mbGet<MbRecordingSearch>(
      'recording',
      { query, limit: 8 },
      TTL.search,
      options,
    )
    const songs = (data.recordings ?? []).map(mapRecording)
    return songs
      .map((entity, i) => ({
        entity,
        confidence: score(entity) - i * 0.005 + (entity.albumType === 'Album' ? 0.01 : 0),
      }))
      .sort((a, b) => b.confidence - a.confidence)
      .map((c) => ({ ...c, confidence: Math.max(0, Math.min(1, c.confidence)) }))
  }
  const data = await mbGet<MbReleaseGroupSearch>(
    'release-group',
    { query, limit: 5 },
    TTL.search,
    options,
  )
  return (data['release-groups'] ?? [])
    .map(mapReleaseGroup)
    .map((entity) => ({ entity, confidence: score(entity) }))
    .sort((a, b) => b.confidence - a.confidence)
}
