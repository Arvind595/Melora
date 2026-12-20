/** App-level data model shared by search results and the saved collection. */

export type ItemType = 'recording' | 'release-group' | 'artist'

export const ITEM_TYPES: readonly ItemType[] = ['recording', 'release-group', 'artist']

export const TYPE_LABEL: Record<ItemType, { one: string; many: string }> = {
  recording: { one: 'Song', many: 'Songs' },
  'release-group': { one: 'Album', many: 'Albums' },
  artist: { one: 'Artist', many: 'Artists' },
}

export interface ArtistRef {
  id: string
  name: string
}

export interface LifeSpan {
  begin?: string
  end?: string
  ended?: boolean
}

interface EntityBase {
  mbid: string
  title: string
  disambiguation?: string
  /** Search relevance (0-100). Only present on search results. */
  score?: number
  genres: string[]
}

export interface SongEntity extends EntityBase {
  type: 'recording'
  artistCredit: string
  artists: ArtistRef[]
  album?: string
  /** Release group of the representative release, used for cover art. */
  albumMbid?: string
  releaseMbid?: string
  albumType?: string
  date?: string
  lengthMs?: number
  isrcs?: string[]
  video?: boolean
  /** Number of near-identical recordings merged into this search result. */
  versions?: number
  versionIds?: string[]
}

export interface AlbumEntity extends EntityBase {
  type: 'release-group'
  artistCredit: string
  artists: ArtistRef[]
  primaryType?: string
  secondaryTypes: string[]
  date?: string
  releaseCount?: number
  releaseMbid?: string
}

export interface ArtistEntity extends EntityBase {
  type: 'artist'
  sortName?: string
  artistType?: string
  country?: string
  area?: string
  beginArea?: string
  lifeSpan?: LifeSpan
  /** Thumbnail from Wikipedia, filled in after saving. */
  imageUrl?: string
}

export type MusicEntity = SongEntity | AlbumEntity | ArtistEntity

export interface CustomLink {
  label: string
  url: string
}

export interface UserFields {
  /** `${type}:${mbid}` */
  key: string
  tags: string[]
  /** 0 = unrated, 1-5 stars */
  rating: number
  notes: string
  /** Exact links found on MusicBrainz, keyed by service id. */
  links: Record<string, string>
  /** Links the user added by hand (a specific YouTube video, say). */
  customLinks: CustomLink[]
  addedAt: number
  updatedAt: number
  enrichedAt?: number
}

export type CollectionItem = MusicEntity & UserFields

/**
 * A set: the user's own category, e.g. a mood ("Chill"), an activity or a
 * playlist. `group` gathers sets of one kind together ("Mood", "Language").
 */
export interface MusicList {
  id: string
  name: string
  description: string
  /** Optional kind of set, e.g. "Mood". Empty string = ungrouped. */
  group: string
  color: string
  itemKeys: string[]
  createdAt: number
  updatedAt: number
}

export interface CacheEntry {
  key: string
  value: unknown
  expiresAt: number
}

export function itemKey(type: ItemType, mbid: string): string {
  return `${type}:${mbid}`
}

export function parseItemKey(key: string): { type: ItemType; mbid: string } | undefined {
  const i = key.lastIndexOf(':')
  if (i < 0) return undefined
  const type = key.slice(0, i) as ItemType
  if (!ITEM_TYPES.includes(type)) return undefined
  return { type, mbid: key.slice(i + 1) }
}

/** In-app route for an entity's detail page. */
export function entityPath(type: ItemType, mbid: string): string {
  if (type === 'recording') return `/song/${mbid}`
  if (type === 'release-group') return `/album/${mbid}`
  return `/artist/${mbid}`
}

export function musicBrainzUrl(type: ItemType, mbid: string): string {
  return `https://musicbrainz.org/${type}/${mbid}`
}

export function isSaved(e: MusicEntity | CollectionItem): e is CollectionItem {
  return 'key' in e && typeof (e as CollectionItem).addedAt === 'number'
}
