import type {
  MbArtist,
  MbArtistSearch,
  MbRecording,
  MbRecordingSearch,
  MbRelease,
  MbReleaseGroup,
  MbReleaseGroupBrowse,
  MbReleaseGroupSearch,
} from '../lib/musicbrainz/types'

/** Sample MusicBrainz responses shaped like the real ws/2 JSON, for unit tests. */

export const QUEEN = {
  id: '0383dadf-2a4e-4d10-a46a-e9e041da8eb3',
  name: 'Queen',
  'sort-name': 'Queen',
}
export const BOWIE = {
  id: '5441c29d-3602-4898-b1a1-b77fa23b8e50',
  name: 'David Bowie',
  'sort-name': 'Bowie, David',
}
const OPERA_RG = 'f8e4c5c4-2d2c-3b54-9b36-2ef6e3b3e8ad'
const OPERA_REL = 'b1c9b4f3-0f4a-4c5e-9f8a-1a7e2d8f4a11'
const GREATEST_RG = 'a3d1b2c4-1111-4c5e-9f8a-1a7e2d8f4a22'
const GREATEST_REL = 'a3d1b2c4-2222-4c5e-9f8a-1a7e2d8f4a33'

export const bohemianStudio: MbRecording = {
  id: 'b1a9c0e9-d987-4042-ae91-78d6a3267d69',
  score: 100,
  title: 'Bohemian Rhapsody',
  length: 354320,
  video: false,
  'artist-credit': [{ name: 'Queen', artist: QUEEN }],
  'first-release-date': '1975-10-31',
  releases: [
    {
      id: GREATEST_REL,
      title: 'Greatest Hits',
      status: 'Official',
      date: '1981-10-26',
      'release-group': {
        id: GREATEST_RG,
        title: 'Greatest Hits',
        'primary-type': 'Album',
        'secondary-types': ['Compilation'],
      },
    },
    {
      id: OPERA_REL,
      title: 'A Night at the Opera',
      status: 'Official',
      date: '1975-11-21',
      'release-group': { id: OPERA_RG, title: 'A Night at the Opera', 'primary-type': 'Album' },
    },
  ],
  isrcs: ['GBUM71029604'],
  tags: [
    { name: 'rock', count: 12 },
    { name: 'progressive rock', count: 5 },
    { name: 'opera', count: 2 },
  ],
}

export const bohemianRemaster: MbRecording = {
  id: 'c2b3d4e5-0000-4042-ae91-78d6a3267d70',
  score: 96,
  title: 'Bohemian Rhapsody (Remastered 2011)',
  length: 355000,
  'artist-credit': [{ name: 'Queen', artist: QUEEN }],
  'first-release-date': '2011-03-14',
  releases: [
    {
      id: 'c2b3d4e5-1111-4042-ae91-78d6a3267d71',
      title: 'A Night at the Opera (2011 remaster)',
      status: 'Official',
      date: '2011-03-14',
      'release-group': { id: OPERA_RG, title: 'A Night at the Opera', 'primary-type': 'Album' },
    },
  ],
}

export const bohemianLive: MbRecording = {
  id: 'd3c4e5f6-0000-4042-ae91-78d6a3267d72',
  score: 90,
  title: 'Bohemian Rhapsody',
  disambiguation: 'live, 1986-07-12: Wembley Stadium, London, UK',
  length: 362000,
  'artist-credit': [{ name: 'Queen', artist: QUEEN }],
  'first-release-date': '1992-05-26',
  releases: [
    {
      id: 'd3c4e5f6-1111-4042-ae91-78d6a3267d73',
      title: 'Live at Wembley ’86',
      status: 'Official',
      date: '1992-05-26',
      'release-group': {
        id: 'd3c4e5f6-2222-4042-ae91-78d6a3267d74',
        title: 'Live at Wembley ’86',
        'primary-type': 'Album',
        'secondary-types': ['Live'],
      },
    },
  ],
}

export const underPressure: MbRecording = {
  id: 'e4d5f6a7-0000-4042-ae91-78d6a3267d75',
  score: 72,
  title: 'Under Pressure',
  length: 248000,
  'artist-credit': [
    { name: 'Queen', joinphrase: ' & ', artist: QUEEN },
    { name: 'David Bowie', artist: BOWIE },
  ],
  'first-release-date': '1981-10-26',
  releases: [
    {
      id: 'e4d5f6a7-1111-4042-ae91-78d6a3267d76',
      title: 'Hot Space',
      status: 'Official',
      date: '1982-05-21',
      'release-group': {
        id: 'e4d5f6a7-2222-4042-ae91-78d6a3267d77',
        title: 'Hot Space',
        'primary-type': 'Album',
      },
    },
  ],
  tags: [{ name: 'rock', count: 4 }],
}

export const recordingSearch: MbRecordingSearch = {
  created: '2026-12-03T10:00:00.000Z',
  count: 412,
  offset: 0,
  recordings: [bohemianStudio, bohemianRemaster, bohemianLive, underPressure],
}

export const operaGroup: MbReleaseGroup = {
  id: OPERA_RG,
  score: 100,
  count: 64,
  title: 'A Night at the Opera',
  'primary-type': 'Album',
  'first-release-date': '1975-11-21',
  'artist-credit': [{ name: 'Queen', artist: QUEEN }],
  releases: [
    { id: OPERA_REL, title: 'A Night at the Opera', status: 'Official', date: '1975-11-21' },
    {
      id: 'c2b3d4e5-1111-4042-ae91-78d6a3267d71',
      title: 'A Night at the Opera',
      status: 'Official',
      date: '2011-03-14',
    },
  ],
  tags: [
    { name: 'rock', count: 9 },
    { name: 'hard rock', count: 3 },
  ],
  genres: [
    { id: 'g1', name: 'Rock', count: 9 },
    { id: 'g2', name: 'Progressive Rock', count: 4 },
  ],
  relations: [
    { type: 'wikidata', url: { resource: 'https://www.wikidata.org/wiki/Q726361' } },
    { type: 'allmusic', url: { resource: 'https://www.allmusic.com/album/mw0000391517' } },
  ],
}

export const releaseGroupSearch: MbReleaseGroupSearch = {
  count: 38,
  offset: 0,
  'release-groups': [
    operaGroup,
    {
      id: GREATEST_RG,
      score: 88,
      count: 120,
      title: 'Greatest Hits',
      'primary-type': 'Album',
      'secondary-types': ['Compilation'],
      'first-release-date': '1981-10-26',
      'artist-credit': [{ name: 'Queen', artist: QUEEN }],
      releases: [
        { id: GREATEST_REL, title: 'Greatest Hits', status: 'Official', date: '1981-10-26' },
      ],
    },
  ],
}

export const queenArtist: MbArtist = {
  id: QUEEN.id,
  score: 100,
  name: 'Queen',
  'sort-name': 'Queen',
  type: 'Group',
  country: 'GB',
  area: { id: 'area-gb', name: 'United Kingdom', 'iso-3166-1-codes': ['GB'] },
  'begin-area': { id: 'area-london', name: 'London' },
  disambiguation: 'UK rock group',
  'life-span': { begin: '1970', end: null, ended: false },
  tags: [
    { name: 'rock', count: 30 },
    { name: 'british', count: 12 },
  ],
  genres: [
    { name: 'rock', count: 30 },
    { name: 'glam rock', count: 10 },
    { name: 'hard rock', count: 8 },
  ],
  relations: [
    { type: 'official homepage', url: { resource: 'https://www.queenonline.com/' } },
    { type: 'wikidata', url: { resource: 'https://www.wikidata.org/wiki/Q15862' } },
    {
      type: 'free streaming',
      url: { resource: 'https://open.spotify.com/artist/1dfeR4HaWDbWqFHLkxsg1d' },
    },
    { type: 'free streaming', url: { resource: 'https://www.deezer.com/artist/412' } },
    {
      type: 'youtube',
      url: { resource: 'https://www.youtube.com/channel/UCiMhD4jzUqG-IgPzUmmytRQ' },
    },
    { type: 'social network', url: { resource: 'https://www.instagram.com/officialqueenmusic/' } },
    { type: 'streaming', url: { resource: 'https://music.apple.com/gb/artist/queen/3296287' } },
  ],
}

export const artistSearch: MbArtistSearch = {
  count: 3,
  offset: 0,
  artists: [
    queenArtist,
    {
      id: 'aa11bb22-0000-4000-8000-000000000001',
      score: 61,
      name: 'Queen Latifah',
      type: 'Person',
      country: 'US',
      'life-span': { begin: '1970-03-18' },
    },
    {
      id: 'aa11bb22-0000-4000-8000-000000000002',
      score: 55,
      name: 'Queens of the Stone Age',
      type: 'Group',
      country: 'US',
      'life-span': { begin: '1996' },
    },
  ],
}

export const recordingLookup: MbRecording = {
  ...bohemianStudio,
  genres: [
    { name: 'progressive rock', count: 6 },
    { name: 'rock', count: 10 },
  ],
  relations: [
    {
      type: 'free streaming',
      url: { resource: 'https://open.spotify.com/track/7tFiyTwD0nx5a1eklYtX2J' },
    },
    { type: 'free streaming', url: { resource: 'https://www.youtube.com/watch?v=fJ9rUzIMcZQ' } },
    { type: 'streaming', url: { resource: 'https://music.youtube.com/watch?v=yk3prd8GER4' } },
  ],
}

export const operaRelease: MbRelease = {
  id: OPERA_REL,
  title: 'A Night at the Opera',
  status: 'Official',
  date: '1975-11-21',
  country: 'GB',
  'artist-credit': [{ name: 'Queen', artist: QUEEN }],
  'release-group': { id: OPERA_RG, title: 'A Night at the Opera', 'primary-type': 'Album' },
  'label-info': [{ 'catalog-number': 'EMTC 103', label: { id: 'emi', name: 'EMI' } }],
  media: [
    {
      position: 1,
      format: '12" Vinyl',
      'track-count': 4,
      tracks: [
        {
          id: 't1',
          number: 'A1',
          position: 1,
          title: 'Death on Two Legs (Dedicated to…)',
          length: 223000,
          recording: { id: 'r-1', title: 'Death on Two Legs (Dedicated to…)', length: 223000 },
        },
        {
          id: 't2',
          number: 'A2',
          position: 2,
          title: 'Lazing on a Sunday Afternoon',
          length: 68000,
          recording: { id: 'r-2', title: 'Lazing on a Sunday Afternoon', length: 68000 },
        },
        {
          id: 't3',
          number: 'B5',
          position: 3,
          title: 'Love of My Life',
          length: 219000,
          recording: { id: 'r-3', title: 'Love of My Life', length: 219000 },
        },
        {
          id: 't4',
          number: 'B6',
          position: 4,
          title: 'Bohemian Rhapsody',
          length: 354320,
          recording: { id: bohemianStudio.id, title: 'Bohemian Rhapsody', length: 354320 },
        },
      ],
    },
  ],
  relations: [
    {
      type: 'free streaming',
      url: { resource: 'https://open.spotify.com/album/1GbtB4zTqAsyfZEsm1RZfx' },
    },
  ],
}

export const queenDiscography: MbReleaseGroupBrowse = {
  'release-group-count': 6,
  'release-group-offset': 0,
  'release-groups': [
    {
      id: OPERA_RG,
      title: 'A Night at the Opera',
      'primary-type': 'Album',
      'secondary-types': [],
      'first-release-date': '1975-11-21',
    },
    {
      id: 'rg-2',
      title: 'News of the World',
      'primary-type': 'Album',
      'secondary-types': [],
      'first-release-date': '1977-10-28',
    },
    {
      id: 'rg-3',
      title: 'Sheer Heart Attack',
      'primary-type': 'Album',
      'secondary-types': [],
      'first-release-date': '1974-11-08',
    },
    {
      id: GREATEST_RG,
      title: 'Greatest Hits',
      'primary-type': 'Album',
      'secondary-types': ['Compilation'],
      'first-release-date': '1981-10-26',
    },
    {
      id: 'rg-5',
      title: 'Live Killers',
      'primary-type': 'Album',
      'secondary-types': ['Live'],
      'first-release-date': '1979-06-22',
    },
    {
      id: 'rg-6',
      title: 'Bohemian Rhapsody',
      'primary-type': 'Single',
      'secondary-types': [],
      'first-release-date': '1975-10-31',
    },
  ],
}
