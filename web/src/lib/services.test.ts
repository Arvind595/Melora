import { describe, expect, it } from 'vitest'
import { queenArtist, recordingLookup } from '../test/fixtures'
import {
  contrastText,
  isValidTemplate,
  linksFromRelations,
  primaryLink,
  resolveLinks,
  searchTermFor,
  serviceIdForUrl,
  spotifyUri,
  type LinkSettings,
} from './services'

const settings: LinkSettings & { defaultService: string } = {
  services: [
    { id: 'spotify', enabled: true },
    { id: 'youtube-music', enabled: true },
    { id: 'apple-music', enabled: true },
    { id: 'amazon-music', enabled: true },
    { id: 'genius', enabled: true },
    { id: 'deezer', enabled: false },
  ],
  customServices: [],
  preferDesktopApp: false,
  region: 'in',
  defaultService: 'youtube-music',
}

const song = {
  type: 'recording' as const,
  title: 'Bohemian Rhapsody',
  artists: [{ name: 'Queen' }],
  artistCredit: 'Queen',
}

describe('serviceIdForUrl', () => {
  it('recognises services, preferring YouTube Music over YouTube', () => {
    expect(serviceIdForUrl('https://music.youtube.com/watch?v=x')).toBe('youtube-music')
    expect(serviceIdForUrl('https://www.youtube.com/watch?v=x')).toBe('youtube')
    expect(serviceIdForUrl('https://youtu.be/x')).toBe('youtube')
    expect(serviceIdForUrl('https://open.spotify.com/track/abc')).toBe('spotify')
    expect(serviceIdForUrl('https://music.amazon.co.uk/albums/x')).toBe('amazon-music')
    expect(serviceIdForUrl('https://artist.bandcamp.com/album/x')).toBe('bandcamp')
    expect(serviceIdForUrl('https://example.com')).toBeUndefined()
    expect(serviceIdForUrl('not a url')).toBeUndefined()
  })
})

describe('linksFromRelations', () => {
  it('separates service links from other web links', () => {
    const { services, web } = linksFromRelations(queenArtist.relations)
    expect(services).toEqual({
      spotify: 'https://open.spotify.com/artist/1dfeR4HaWDbWqFHLkxsg1d',
      deezer: 'https://www.deezer.com/artist/412',
      youtube: 'https://www.youtube.com/channel/UCiMhD4jzUqG-IgPzUmmytRQ',
      'apple-music': 'https://music.apple.com/gb/artist/queen/3296287',
    })
    expect(web.map((w) => w.label)).toEqual(['Official website', 'Wikidata', 'instagram.com'])
  })
})

describe('resolveLinks', () => {
  it('uses search URLs in the user order, skipping disabled services', () => {
    const links = resolveLinks(song, settings, 'player')
    expect(links.map((l) => l.serviceId)).toEqual([
      'spotify',
      'youtube-music',
      'apple-music',
      'amazon-music',
    ])
    expect(links[0].url).toBe('https://open.spotify.com/search/Bohemian%20Rhapsody%20Queen/tracks')
    expect(links[2].url).toBe('https://music.apple.com/in/search?term=Bohemian%20Rhapsody%20Queen')
    expect(links[3].url).toBe('https://music.amazon.in/search/Bohemian%20Rhapsody%20Queen')
    expect(links.every((l) => !l.exact)).toBe(true)
  })

  it('prefers exact links from MusicBrainz', () => {
    const exact = linksFromRelations(recordingLookup.relations).services
    const links = resolveLinks({ ...song, links: exact }, settings, 'player')
    expect(links[0]).toMatchObject({
      exact: true,
      url: 'https://open.spotify.com/track/7tFiyTwD0nx5a1eklYtX2J',
    })
    expect(links[1]).toMatchObject({
      exact: true,
      url: 'https://music.youtube.com/watch?v=yk3prd8GER4',
    })
  })

  it('opens the desktop app when preferred', () => {
    const app = { ...settings, preferDesktopApp: true }
    expect(resolveLinks(song, app, 'player')[0].url).toBe(
      'spotify:search:Bohemian%20Rhapsody%20Queen',
    )
    const exact = {
      ...song,
      links: { spotify: 'https://open.spotify.com/intl-de/track/7tFiyTwD0nx5a1eklYtX2J' },
    }
    expect(resolveLinks(exact, app, 'player')[0].url).toBe('spotify:track:7tFiyTwD0nx5a1eklYtX2J')
  })

  it('fills custom service templates', () => {
    const custom = {
      ...settings,
      customServices: [
        {
          id: 'custom-1',
          name: 'My Radio',
          template: 'https://radio.example/find?a={artist}&t={title}',
          color: '#123456',
        },
      ],
    }
    const link = resolveLinks(song, custom, 'player').at(-1)
    expect(link).toMatchObject({
      serviceId: 'custom-1',
      url: 'https://radio.example/find?a=Queen&t=Bohemian%20Rhapsody',
    })
  })

  it('keeps info services separate and picks the default service', () => {
    expect(resolveLinks(song, settings, 'info').map((l) => l.serviceId)).toEqual(['genius'])
    expect(primaryLink(song, settings)?.serviceId).toBe('youtube-music')
    expect(primaryLink(song, { ...settings, defaultService: 'deezer' })?.serviceId).toBe('spotify')
  })
})

describe('helpers', () => {
  it('builds search terms', () => {
    expect(searchTermFor(song)).toBe('Bohemian Rhapsody Queen')
    expect(searchTermFor({ type: 'artist', title: 'Queen' })).toBe('Queen')
  })

  it('converts Spotify URLs to app URIs', () => {
    expect(spotifyUri('https://open.spotify.com/album/1GbtB4zTqAsyfZEsm1RZfx?si=1')).toBe(
      'spotify:album:1GbtB4zTqAsyfZEsm1RZfx',
    )
    expect(spotifyUri('https://example.com/album/1')).toBeUndefined()
  })

  it('validates custom templates', () => {
    expect(isValidTemplate('https://x.example/search?q={query}')).toBe(true)
    expect(isValidTemplate('https://x.example/search')).toBe(false)
    expect(isValidTemplate('javascript:alert({query})')).toBe(false)
  })

  it('picks readable badge text colours', () => {
    expect(contrastText('#FFE600')).toBe('#111')
    expect(contrastText('#2B2B2B')).toBe('#fff')
  })
})
