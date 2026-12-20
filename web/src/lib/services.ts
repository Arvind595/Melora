import type { MbRelation } from './musicbrainz/types'
import type { ItemType, MusicEntity } from './types'

/**
 * Music services the app can open. Each one has a search URL so every song,
 * album and artist can be opened even when MusicBrainz has no direct link.
 * Add a service here and it appears in Settings automatically.
 */

export type ServiceKind = 'player' | 'info'

export interface LinkContext {
  type: ItemType
  /** Two-letter country code, used for storefront-based services. */
  region: string
}

export interface ServiceDef {
  id: string
  name: string
  /** One or two letters shown in the service badge. */
  short: string
  color: string
  kind: ServiceKind
  /** Matches hostnames of direct links found on MusicBrainz. */
  hosts: RegExp
  search: (query: string, ctx: LinkContext) => string
  /** URI that opens the desktop app instead of the website. */
  app?: (query: string, ctx: LinkContext) => string
  defaultEnabled: boolean
}

const enc = encodeURIComponent

const AMAZON_HOSTS: Record<string, string> = {
  in: 'music.amazon.in',
  gb: 'music.amazon.co.uk',
  de: 'music.amazon.de',
  fr: 'music.amazon.fr',
  it: 'music.amazon.it',
  es: 'music.amazon.es',
  jp: 'music.amazon.co.jp',
  ca: 'music.amazon.ca',
  au: 'music.amazon.com.au',
  br: 'music.amazon.com.br',
  mx: 'music.amazon.com.mx',
}

function typeSuffix(
  type: ItemType,
  names: { song: string; album: string; artist: string },
): string {
  if (type === 'artist') return names.artist
  if (type === 'release-group') return names.album
  return names.song
}

export const BUILTIN_SERVICES: readonly ServiceDef[] = [
  {
    id: 'spotify',
    name: 'Spotify',
    short: 'S',
    color: '#1DB954',
    kind: 'player',
    hosts: /(^|\.)spotify\.com$/,
    search: (q, { type }) =>
      `https://open.spotify.com/search/${enc(q)}/${typeSuffix(type, { song: 'tracks', album: 'albums', artist: 'artists' })}`,
    app: (q) => `spotify:search:${enc(q)}`,
    defaultEnabled: true,
  },
  {
    id: 'youtube-music',
    name: 'YouTube Music',
    short: 'YM',
    color: '#FF0033',
    kind: 'player',
    hosts: /^music\.youtube\.com$/,
    search: (q) => `https://music.youtube.com/search?q=${enc(q)}`,
    defaultEnabled: true,
  },
  {
    id: 'youtube',
    name: 'YouTube',
    short: 'YT',
    color: '#E62117',
    kind: 'player',
    hosts: /^((www|m)\.)?(youtube\.com|youtu\.be)$/,
    search: (q) => `https://www.youtube.com/results?search_query=${enc(q)}`,
    defaultEnabled: true,
  },
  {
    id: 'apple-music',
    name: 'Apple Music',
    short: 'A',
    color: '#FA243C',
    kind: 'player',
    hosts: /^(music|itunes|geo\.music)\.apple\.com$/,
    search: (q, { region }) => `https://music.apple.com/${region || 'us'}/search?term=${enc(q)}`,
    defaultEnabled: true,
  },
  {
    id: 'amazon-music',
    name: 'Amazon Music',
    short: 'am',
    color: '#00A8E1',
    kind: 'player',
    hosts: /^music\.amazon\./,
    search: (q, { region }) =>
      `https://${AMAZON_HOSTS[region] ?? 'music.amazon.com'}/search/${enc(q)}`,
    defaultEnabled: true,
  },
  {
    id: 'deezer',
    name: 'Deezer',
    short: 'D',
    color: '#A238FF',
    kind: 'player',
    hosts: /(^|\.)deezer\.com$/,
    search: (q, { type }) =>
      `https://www.deezer.com/search/${enc(q)}/${typeSuffix(type, { song: 'track', album: 'album', artist: 'artist' })}`,
    defaultEnabled: true,
  },
  {
    id: 'tidal',
    name: 'TIDAL',
    short: 'T',
    color: '#2B2B2B',
    kind: 'player',
    hosts: /(^|\.)tidal\.com$/,
    search: (q) => `https://listen.tidal.com/search?q=${enc(q)}`,
    defaultEnabled: true,
  },
  {
    id: 'soundcloud',
    name: 'SoundCloud',
    short: 'SC',
    color: '#FF5500',
    kind: 'player',
    hosts: /(^|\.)soundcloud\.com$/,
    search: (q) => `https://soundcloud.com/search?q=${enc(q)}`,
    defaultEnabled: true,
  },
  {
    id: 'jiosaavn',
    name: 'JioSaavn',
    short: 'JS',
    color: '#1FA898',
    kind: 'player',
    hosts: /(^|\.)(jiosaavn|saavn)\.com$/,
    search: (q) => `https://www.jiosaavn.com/search/${enc(q)}`,
    defaultEnabled: true,
  },
  {
    id: 'gaana',
    name: 'Gaana',
    short: 'G',
    color: '#E72C30',
    kind: 'player',
    hosts: /(^|\.)gaana\.com$/,
    search: (q) => `https://gaana.com/search/${enc(q)}`,
    defaultEnabled: true,
  },
  {
    id: 'bandcamp',
    name: 'Bandcamp',
    short: 'bc',
    color: '#1DA0C3',
    kind: 'player',
    hosts: /(^|\.)bandcamp\.com$/,
    search: (q) => `https://bandcamp.com/search?q=${enc(q)}`,
    defaultEnabled: false,
  },
  {
    id: 'genius',
    name: 'Genius lyrics',
    short: 'G',
    color: '#FFE600',
    kind: 'info',
    hosts: /(^|\.)genius\.com$/,
    search: (q) => `https://genius.com/search?q=${enc(q)}`,
    defaultEnabled: true,
  },
  {
    id: 'lastfm',
    name: 'Last.fm',
    short: 'fm',
    color: '#D51007',
    kind: 'info',
    hosts: /(^|\.)last\.fm$/,
    search: (q, { type }) =>
      `https://www.last.fm/search/${typeSuffix(type, { song: 'tracks', album: 'albums', artist: 'artists' })}?q=${enc(q)}`,
    defaultEnabled: false,
  },
]

const BUILTIN_BY_ID = new Map(BUILTIN_SERVICES.map((s) => [s.id, s]))

export function getBuiltinService(id: string): ServiceDef | undefined {
  return BUILTIN_BY_ID.get(id)
}

export interface CustomService {
  id: string
  name: string
  /** URL with {query}, {title} and/or {artist} placeholders. */
  template: string
  color: string
}

export function isValidTemplate(template: string): boolean {
  try {
    const url = new URL(template.replace(/\{(query|title|artist)\}/g, 'x'))
    return (
      (url.protocol === 'https:' || url.protocol === 'http:') &&
      /\{(query|title|artist)\}/.test(template)
    )
  } catch {
    return false
  }
}

function customToDef(custom: CustomService): ServiceDef {
  return {
    id: custom.id,
    name: custom.name,
    short: custom.name.replace(/[^\p{L}\p{N}]/gu, '').slice(0, 2) || '?',
    color: custom.color,
    kind: 'player',
    hosts: /$^/,
    search: (q) => custom.template.replace(/\{query\}/g, enc(q)),
    defaultEnabled: true,
  }
}

type LinkSource = Pick<MusicEntity, 'type' | 'title'> & {
  artists?: Array<{ name: string }>
  artistCredit?: string
}

/** Words sent to a service's search: "Title Artist" or the artist name. */
export function searchTermFor(entity: LinkSource): string {
  if (entity.type === 'artist') return entity.title
  const artist = entity.artists?.[0]?.name ?? entity.artistCredit ?? ''
  return `${entity.title} ${artist}`.trim()
}

/** Turns an open.spotify.com URL into a spotify: URI for the desktop app. */
export function spotifyUri(url: string): string | undefined {
  try {
    const u = new URL(url)
    if (!/(^|\.)spotify\.com$/.test(u.hostname)) return undefined
    const parts = u.pathname.split('/').filter((p) => p && !p.startsWith('intl-'))
    if (parts.length >= 2 && ['track', 'album', 'artist', 'playlist'].includes(parts[0])) {
      return `spotify:${parts[0]}:${parts[1]}`
    }
  } catch {
    // not a URL
  }
  return undefined
}

export function serviceIdForUrl(url: string): string | undefined {
  let host: string
  try {
    host = new URL(url).hostname.toLowerCase()
  } catch {
    return undefined
  }
  // music.youtube.com must win over the generic youtube.com pattern.
  for (const service of BUILTIN_SERVICES) {
    if (service.hosts.test(host)) return service.id
  }
  return undefined
}

export interface WebLink {
  label: string
  url: string
  type: string
}

const RELATION_LABELS: Record<string, string> = {
  'official homepage': 'Official website',
  wikidata: 'Wikidata',
  wikipedia: 'Wikipedia',
  discogs: 'Discogs',
  allmusic: 'AllMusic',
  'social network': 'Social',
  'video channel': 'Video channel',
  lyrics: 'Lyrics',
  bandcamp: 'Bandcamp',
  songkick: 'Songkick',
  setlistfm: 'setlist.fm',
  'last.fm': 'Last.fm',
  imdb: 'IMDb',
  'other databases': 'Database',
}

function hostLabel(url: string): string {
  try {
    return new URL(url).hostname.replace(/^www\./, '')
  } catch {
    return url
  }
}

/**
 * Splits MusicBrainz URL relationships into direct service links (Spotify
 * track, YouTube video, ...) and other useful web links.
 */
export function linksFromRelations(relations?: MbRelation[]): {
  services: Record<string, string>
  web: WebLink[]
} {
  const services: Record<string, string> = {}
  const web: WebLink[] = []
  const seen = new Set<string>()
  const sorted = [...(relations ?? [])].sort(
    (a, b) => Number(a.ended ?? false) - Number(b.ended ?? false),
  )
  for (const rel of sorted) {
    const url = rel.url?.resource
    if (!url || seen.has(url)) continue
    seen.add(url)
    const serviceId = serviceIdForUrl(url)
    if (serviceId) {
      services[serviceId] ??= url
      continue
    }
    if (rel.type === 'image') continue
    const base = RELATION_LABELS[rel.type]
    const label =
      rel.type === 'social network' ||
      rel.type === 'streaming' ||
      rel.type === 'free streaming' ||
      !base
        ? hostLabel(url)
        : base
    web.push({ label, url, type: rel.type })
  }
  return { services, web }
}

export interface ResolvedLink {
  serviceId: string
  name: string
  short: string
  color: string
  kind: ServiceKind
  url: string
  /** True when the link goes straight to this item rather than a search. */
  exact: boolean
}

export interface LinkSettings {
  services: Array<{ id: string; enabled: boolean }>
  customServices: CustomService[]
  preferDesktopApp: boolean
  region: string
}

/** All enabled services, in the user's order, with custom services last. */
export function enabledServices(settings: LinkSettings, kind?: ServiceKind): ServiceDef[] {
  const out: ServiceDef[] = []
  for (const pref of settings.services) {
    if (!pref.enabled) continue
    const def = BUILTIN_BY_ID.get(pref.id)
    if (def && (!kind || def.kind === kind)) out.push(def)
  }
  if (!kind || kind === 'player') {
    for (const custom of settings.customServices) out.push(customToDef(custom))
  }
  return out
}

export function resolveLink(
  def: ServiceDef,
  entity: LinkSource & { links?: Record<string, string> },
  settings: LinkSettings,
  customTemplate?: CustomService,
): ResolvedLink {
  const ctx: LinkContext = { type: entity.type, region: settings.region }
  const query = searchTermFor(entity)
  const exactUrl = entity.links?.[def.id]
  let url: string
  if (exactUrl) {
    url =
      settings.preferDesktopApp && def.id === 'spotify'
        ? (spotifyUri(exactUrl) ?? exactUrl)
        : exactUrl
  } else if (customTemplate) {
    const artist =
      entity.type === 'artist'
        ? entity.title
        : (entity.artists?.[0]?.name ?? entity.artistCredit ?? '')
    url = customTemplate.template
      .replace(/\{query\}/g, enc(query))
      .replace(/\{title\}/g, enc(entity.title))
      .replace(/\{artist\}/g, enc(artist))
  } else {
    url = settings.preferDesktopApp && def.app ? def.app(query, ctx) : def.search(query, ctx)
  }
  return {
    serviceId: def.id,
    name: def.name,
    short: def.short,
    color: def.color,
    kind: def.kind,
    url,
    exact: !!exactUrl,
  }
}

export function resolveLinks(
  entity: LinkSource & { links?: Record<string, string> },
  settings: LinkSettings,
  kind?: ServiceKind,
): ResolvedLink[] {
  const customById = new Map(settings.customServices.map((c) => [c.id, c]))
  return enabledServices(settings, kind).map((def) =>
    resolveLink(def, entity, settings, customById.get(def.id)),
  )
}

/** Link for the quick "Open" button: the default service, else the first enabled one. */
export function primaryLink(
  entity: LinkSource & { links?: Record<string, string> },
  settings: LinkSettings & { defaultService: string },
): ResolvedLink | undefined {
  const links = resolveLinks(entity, settings, 'player')
  return links.find((l) => l.serviceId === settings.defaultService) ?? links[0]
}

/** Readable contrasting text colour (black or white) for a badge background. */
export function contrastText(hex: string): string {
  const m = /^#?([0-9a-f]{6})$/i.exec(hex)
  if (!m) return '#fff'
  const n = Number.parseInt(m[1], 16)
  const [r, g, b] = [(n >> 16) & 255, (n >> 8) & 255, n & 255].map((v) => {
    const c = v / 255
    return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4
  })
  const luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
  return luminance > 0.4 ? '#111' : '#fff'
}
