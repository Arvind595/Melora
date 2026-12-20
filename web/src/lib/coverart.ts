import type { CollectionItem, ItemType, MusicEntity } from './types'

/** Cover Art Archive URLs. Images that don't exist return 404 and the UI falls back. */

const CAA = 'https://coverartarchive.org'

export type CoverSize = 250 | 500 | 1200

export function releaseGroupCover(mbid: string, size: CoverSize = 250): string {
  return `${CAA}/release-group/${mbid}/front-${size}`
}

export function releaseCover(mbid: string, size: CoverSize = 250): string {
  return `${CAA}/release/${mbid}/front-${size}`
}

export interface CoverSource {
  type: ItemType
  mbid: string
  albumMbid?: string
  releaseMbid?: string
  imageUrl?: string
}

/** Candidate image URLs in order of preference. */
export function coverSources(source: CoverSource, size: CoverSize = 250): string[] {
  if (source.type === 'artist') return source.imageUrl ? [source.imageUrl] : []
  const urls: string[] = []
  if (source.type === 'release-group') urls.push(releaseGroupCover(source.mbid, size))
  else if (source.albumMbid) urls.push(releaseGroupCover(source.albumMbid, size))
  if (source.releaseMbid) urls.push(releaseCover(source.releaseMbid, size))
  return urls
}

/** Cover source for any saved item or search result. */
export function itemCoverSource(item: MusicEntity | CollectionItem): CoverSource {
  if (item.type === 'artist') return { type: item.type, mbid: item.mbid, imageUrl: item.imageUrl }
  if (item.type === 'release-group')
    return { type: item.type, mbid: item.mbid, releaseMbid: item.releaseMbid }
  return {
    type: item.type,
    mbid: item.mbid,
    albumMbid: item.albumMbid,
    releaseMbid: item.releaseMbid,
  }
}
