/** Subset of the MusicBrainz JSON web service (ws/2) used by the app. */

export interface MbArtistCreditEntry {
  name: string
  joinphrase?: string
  artist: { id: string; name: string; 'sort-name'?: string; disambiguation?: string }
}

export interface MbTag {
  name: string
  count: number
}

export interface MbGenre extends MbTag {
  id?: string
  disambiguation?: string
}

export interface MbRelation {
  type: string
  'target-type'?: string
  direction?: string
  ended?: boolean
  url?: { id?: string; resource: string }
}

export interface MbReleaseGroupRef {
  id: string
  title?: string
  'primary-type'?: string | null
  'secondary-types'?: string[]
  'first-release-date'?: string
}

export interface MbReleaseRef {
  id: string
  title: string
  status?: string | null
  date?: string
  country?: string | null
  'release-group'?: MbReleaseGroupRef
  'artist-credit'?: MbArtistCreditEntry[]
  'track-count'?: number
}

export interface MbRecording {
  id: string
  score?: number
  title: string
  length?: number | null
  video?: boolean | null
  disambiguation?: string
  'artist-credit'?: MbArtistCreditEntry[]
  'first-release-date'?: string
  releases?: MbReleaseRef[]
  isrcs?: string[]
  tags?: MbTag[]
  genres?: MbGenre[]
  relations?: MbRelation[]
}

export interface MbReleaseGroup {
  id: string
  score?: number
  count?: number
  title: string
  'primary-type'?: string | null
  'secondary-types'?: string[]
  'first-release-date'?: string
  disambiguation?: string
  'artist-credit'?: MbArtistCreditEntry[]
  releases?: MbReleaseRef[]
  tags?: MbTag[]
  genres?: MbGenre[]
  relations?: MbRelation[]
}

export interface MbArea {
  id: string
  name: string
  'iso-3166-1-codes'?: string[]
}

export interface MbArtist {
  id: string
  score?: number
  name: string
  'sort-name'?: string
  type?: string | null
  country?: string | null
  area?: MbArea | null
  'begin-area'?: MbArea | null
  disambiguation?: string
  'life-span'?: { begin?: string | null; end?: string | null; ended?: boolean | null }
  aliases?: Array<{
    name: string
    locale?: string | null
    primary?: boolean | null
    type?: string | null
  }>
  tags?: MbTag[]
  genres?: MbGenre[]
  relations?: MbRelation[]
}

export interface MbTrack {
  id: string
  number: string
  position: number
  title: string
  length?: number | null
  recording: MbRecording
  'artist-credit'?: MbArtistCreditEntry[]
}

export interface MbMedium {
  position: number
  format?: string | null
  title?: string
  'track-count': number
  tracks?: MbTrack[]
}

export interface MbRelease {
  id: string
  title: string
  status?: string | null
  date?: string
  country?: string | null
  barcode?: string | null
  disambiguation?: string
  'artist-credit'?: MbArtistCreditEntry[]
  'release-group'?: MbReleaseGroupRef
  media?: MbMedium[]
  'label-info'?: Array<{
    'catalog-number'?: string | null
    label?: { id: string; name: string } | null
  }>
  relations?: MbRelation[]
}

interface MbSearchResponse {
  created?: string
  count: number
  offset: number
}

export interface MbRecordingSearch extends MbSearchResponse {
  recordings: MbRecording[]
}

export interface MbReleaseGroupSearch extends MbSearchResponse {
  'release-groups': MbReleaseGroup[]
}

export interface MbArtistSearch extends MbSearchResponse {
  artists: MbArtist[]
}

export interface MbReleaseGroupBrowse {
  'release-group-count': number
  'release-group-offset': number
  'release-groups': MbReleaseGroup[]
}
