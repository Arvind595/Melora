import { describe, expect, it } from 'vitest'
import {
  artistSearch,
  bohemianLive,
  bohemianRemaster,
  bohemianStudio,
  operaGroup,
  queenDiscography,
  underPressure,
} from '../../test/fixtures'
import {
  creditString,
  dedupeSongs,
  discographySection,
  mapArtist,
  mapRecording,
  mapReleaseGroup,
} from './mappers'
import { buildMatchQuery, buildSearchQuery, escapeLucene } from './query'

describe('escapeLucene', () => {
  it('escapes special characters and neutralises operators', () => {
    expect(escapeLucene('AC/DC: "Back in Black"')).toBe('AC\\/DC\\: \\"Back in Black\\"')
    expect(escapeLucene('rock AND roll')).toBe('rock and roll')
    expect(escapeLucene('(what?)')).toBe('\\(what\\?\\)')
  })
})

describe('buildSearchQuery', () => {
  it('sends plain words as a dismax query', () => {
    expect(buildSearchQuery('recording', ' love ')).toEqual({ query: 'love', dismax: true })
  })

  it('turns "Artist - Title" into a fielded query', () => {
    const q = buildSearchQuery('recording', 'Queen - Bohemian Rhapsody')
    expect(q.dismax).toBe(false)
    expect(q.query).toBe('recording:(Bohemian Rhapsody) AND artist:(Queen)')
    expect(q).toMatchObject({ title: 'Bohemian Rhapsody', artist: 'Queen' })
  })

  it('uses the release group field for albums', () => {
    expect(buildSearchQuery('release-group', 'Queen - Jazz').query).toBe(
      'releasegroup:(Jazz) AND artist:(Queen)',
    )
  })

  it('applies an explicit artist filter', () => {
    expect(buildSearchQuery('recording', 'love', { artist: 'AC/DC' }).query).toBe(
      'recording:(love) AND artist:(AC\\/DC)',
    )
  })

  it('searches the artist part in the artist tab', () => {
    expect(buildSearchQuery('artist', 'Queen - Bohemian Rhapsody')).toEqual({
      query: 'Queen',
      dismax: true,
    })
  })

  it('builds bulk-match queries', () => {
    expect(buildMatchQuery('recording', 'Yellow', 'Coldplay')).toBe(
      'recording:(Yellow) AND artist:(Coldplay)',
    )
    expect(buildMatchQuery('artist', 'Sigur Rós')).toBe('artist:(Sigur Rós)')
  })
})

describe('mappers', () => {
  it('maps a recording and prefers the studio album over a compilation', () => {
    const song = mapRecording(bohemianStudio)
    expect(song).toMatchObject({
      type: 'recording',
      mbid: bohemianStudio.id,
      title: 'Bohemian Rhapsody',
      artistCredit: 'Queen',
      album: 'A Night at the Opera',
      albumType: 'Album',
      date: '1975-10-31',
      lengthMs: 354320,
      genres: ['rock', 'progressive rock', 'opera'],
    })
    expect(song.artists).toEqual([{ id: '0383dadf-2a4e-4d10-a46a-e9e041da8eb3', name: 'Queen' }])
  })

  it('joins artist credits with their join phrases', () => {
    expect(creditString(underPressure['artist-credit'])).toBe('Queen & David Bowie')
    expect(mapRecording(underPressure).artists.map((a) => a.name)).toEqual(['Queen', 'David Bowie'])
  })

  it('merges remasters and live versions into one result', () => {
    const songs = [bohemianStudio, bohemianRemaster, bohemianLive, underPressure].map(mapRecording)
    const deduped = dedupeSongs(songs)
    expect(deduped).toHaveLength(2)
    expect(deduped[0]).toMatchObject({ mbid: bohemianStudio.id, versions: 3, date: '1975-10-31' })
    expect(deduped[0].versionIds).toEqual([bohemianStudio.id, bohemianRemaster.id, bohemianLive.id])
    expect(deduped[1].mbid).toBe(underPressure.id)
  })

  it('maps release groups and prefers genres over tags', () => {
    const album = mapReleaseGroup(operaGroup)
    expect(album).toMatchObject({
      type: 'release-group',
      title: 'A Night at the Opera',
      primaryType: 'Album',
      secondaryTypes: [],
      releaseCount: 64,
      releaseMbid: 'b1c9b4f3-0f4a-4c5e-9f8a-1a7e2d8f4a11',
      genres: ['rock', 'progressive rock'],
    })
  })

  it('maps artists', () => {
    const artist = mapArtist(artistSearch.artists[0])
    expect(artist).toMatchObject({
      type: 'artist',
      title: 'Queen',
      artistType: 'Group',
      country: 'GB',
      area: 'United Kingdom',
      beginArea: 'London',
      lifeSpan: { begin: '1970', ended: false },
      genres: ['rock', 'glam rock', 'hard rock'],
    })
  })

  it('sorts discography entries into sections', () => {
    const sections = queenDiscography['release-groups'].map((rg) =>
      discographySection(mapReleaseGroup(rg)),
    )
    expect(sections).toEqual(['Albums', 'Albums', 'Albums', 'Compilations', 'Live', 'Singles'])
  })
})
