import { countryName, yearOf } from './format'
import type { ArtistEntity, CollectionItem } from './types'

/** Short facts about an artist: type, country and start year. */
export function artistMeta(
  artist: ArtistEntity | Extract<CollectionItem, { type: 'artist' }>,
): string[] {
  const parts: string[] = []
  if (artist.artistType) parts.push(artist.artistType)
  const place = countryName(artist.country) ?? artist.area
  if (place) parts.push(place)
  const begin = yearOf(artist.lifeSpan?.begin)
  if (begin) parts.push(String(begin))
  return parts
}
