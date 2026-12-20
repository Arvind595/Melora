import { baseTitle, normalize } from '../text'
import type { AlbumEntity, ArtistEntity, ArtistRef, SongEntity } from '../types'
import type {
  MbArtist,
  MbArtistCreditEntry,
  MbGenre,
  MbRecording,
  MbReleaseGroup,
  MbReleaseRef,
  MbTag,
} from './types'

/** Converts raw MusicBrainz objects into the app's entity model. */

export function creditString(credit?: MbArtistCreditEntry[]): string {
  return (credit ?? [])
    .map((c) => `${c.name}${c.joinphrase ?? ''}`)
    .join('')
    .trim()
}

export function creditArtists(credit?: MbArtistCreditEntry[]): ArtistRef[] {
  const seen = new Set<string>()
  const out: ArtistRef[] = []
  for (const c of credit ?? []) {
    if (!c.artist?.id || seen.has(c.artist.id)) continue
    seen.add(c.artist.id)
    out.push({ id: c.artist.id, name: c.artist.name })
  }
  return out
}

/** Genres when MusicBrainz has them, otherwise the most-voted tags. */
export function topGenres(source: { genres?: MbGenre[]; tags?: MbTag[] }, limit = 5): string[] {
  const list: MbTag[] = source.genres?.length ? source.genres : (source.tags ?? [])
  return [...list]
    .filter((t) => t.count >= 0)
    .sort((a, b) => b.count - a.count)
    .slice(0, limit)
    .map((t) => t.name.toLowerCase())
}

const WEAK_SECONDARY = new Set([
  'Compilation',
  'Live',
  'DJ-mix',
  'Mixtape/Street',
  'Remix',
  'Demo',
  'Interview',
  'Spokenword',
  'Audiobook',
  'Audio drama',
  'Field recording',
])

/** Scores a release for "which album is this song from?". Soundtracks are not penalised. */
function releaseRank(release: MbReleaseRef): number {
  let score = 0
  if (release.status === 'Official') score += 4
  else if (release.status === 'Bootleg') score -= 3
  const group = release['release-group']
  const primary = group?.['primary-type']
  if (primary === 'Album') score += 3
  else if (primary === 'Single' || primary === 'EP') score += 2
  const secondary = group?.['secondary-types'] ?? []
  if (secondary.some((s) => WEAK_SECONDARY.has(s))) score -= 3
  else score += 1
  return score
}

function dateKey(date?: string | null): string {
  return date && date.length >= 4 ? date : '9999'
}

export function pickRelease<T extends MbReleaseRef>(releases?: T[]): T | undefined {
  if (!releases?.length) return undefined
  return [...releases].sort(
    (a, b) => releaseRank(b) - releaseRank(a) || dateKey(a.date).localeCompare(dateKey(b.date)),
  )[0]
}

export function mapRecording(r: MbRecording): SongEntity {
  const release = pickRelease(r.releases)
  const group = release?.['release-group']
  return {
    type: 'recording',
    mbid: r.id,
    title: r.title,
    disambiguation: r.disambiguation || undefined,
    score: r.score,
    artistCredit: creditString(r['artist-credit']),
    artists: creditArtists(r['artist-credit']),
    album: group?.title ?? release?.title,
    albumMbid: group?.id,
    releaseMbid: release?.id,
    albumType: group?.['primary-type'] ?? undefined,
    date: r['first-release-date'] || release?.date || undefined,
    lengthMs: r.length ?? undefined,
    isrcs: r.isrcs?.length ? r.isrcs : undefined,
    video: r.video ?? undefined,
    genres: topGenres(r),
  }
}

export function mapReleaseGroup(rg: MbReleaseGroup): AlbumEntity {
  const release = pickRelease(rg.releases)
  return {
    type: 'release-group',
    mbid: rg.id,
    title: rg.title,
    disambiguation: rg.disambiguation || undefined,
    score: rg.score,
    artistCredit: creditString(rg['artist-credit']),
    artists: creditArtists(rg['artist-credit']),
    primaryType: rg['primary-type'] ?? undefined,
    secondaryTypes: rg['secondary-types'] ?? [],
    date: rg['first-release-date'] || undefined,
    releaseCount: rg.count ?? rg.releases?.length,
    releaseMbid: release?.id,
    genres: topGenres(rg),
  }
}

export function mapArtist(a: MbArtist): ArtistEntity {
  const span = a['life-span']
  return {
    type: 'artist',
    mbid: a.id,
    title: a.name,
    sortName: a['sort-name'],
    disambiguation: a.disambiguation || undefined,
    score: a.score,
    artistType: a.type ?? undefined,
    country: a.country ?? a.area?.['iso-3166-1-codes']?.[0] ?? undefined,
    area: a.area?.name,
    beginArea: a['begin-area']?.name,
    lifeSpan: span
      ? {
          begin: span.begin ?? undefined,
          end: span.end ?? undefined,
          ended: span.ended ?? undefined,
        }
      : undefined,
    genres: topGenres(a),
  }
}

/** Groups key for treating remasters, live cuts and re-releases as one song. */
export function songGroupKey(song: SongEntity): string {
  return `${normalize(baseTitle(song.title))}|${normalize(song.artistCredit)}`
}

const WEAK_DISAMBIGUATION =
  /\b(live|remix|demo|instrumental|karaoke|acoustic|edit|version|cover|rehearsal)\b/i

function songQuality(song: SongEntity): number {
  let q = (song.score ?? 0) / 25
  if (song.albumType === 'Album') q += 2
  else if (song.albumType) q += 1
  if (song.video) q -= 2
  if (song.disambiguation && WEAK_DISAMBIGUATION.test(song.disambiguation)) q -= 3
  if (/\b(live|remix|karaoke|instrumental)\b/i.test(song.title)) q -= 1
  return q
}

/**
 * Collapses near-identical recordings (same song on many compilations, remasters
 * or live albums) into one result. Order follows the first appearance, so the
 * search ranking is kept; the best-looking version represents the group.
 */
export function dedupeSongs(songs: SongEntity[]): SongEntity[] {
  const groups = new Map<string, SongEntity[]>()
  for (const song of songs) {
    const key = songGroupKey(song)
    const group = groups.get(key)
    if (group) group.push(song)
    else groups.set(key, [song])
  }
  return [...groups.values()].map((group) => {
    if (group.length === 1) return group[0]
    const best = [...group].sort(
      (a, b) => songQuality(b) - songQuality(a) || dateKey(a.date).localeCompare(dateKey(b.date)),
    )[0]
    const earliest = group
      .map((s) => s.date)
      .filter((d): d is string => !!d)
      .sort()[0]
    return {
      ...best,
      date: earliest ?? best.date,
      versions: group.reduce((n, s) => n + (s.versions ?? 1), 0),
      versionIds: group.flatMap((s) => s.versionIds ?? [s.mbid]),
    }
  })
}

/** Release types shown as sections on an artist page, in display order. */
export const DISCOGRAPHY_SECTIONS = [
  'Albums',
  'EPs',
  'Singles',
  'Soundtracks',
  'Live',
  'Compilations',
  'Other',
] as const

export type DiscographySection = (typeof DISCOGRAPHY_SECTIONS)[number]

export function discographySection(album: AlbumEntity): DiscographySection {
  const secondary = album.secondaryTypes
  if (secondary.includes('Soundtrack')) return 'Soundtracks'
  if (secondary.includes('Live')) return 'Live'
  if (secondary.includes('Compilation')) return 'Compilations'
  if (secondary.length > 0) return 'Other'
  if (album.primaryType === 'Album') return 'Albums'
  if (album.primaryType === 'EP') return 'EPs'
  if (album.primaryType === 'Single') return 'Singles'
  return 'Other'
}
