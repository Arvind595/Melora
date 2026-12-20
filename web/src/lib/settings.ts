import { useSyncExternalStore } from 'react'
import { BUILTIN_SERVICES, isValidTemplate, type CustomService } from './services'
import type { LineOrder } from './text'

export type ThemeMode = 'system' | 'light' | 'dark'
export type AccentName = 'blue' | 'violet' | 'teal' | 'orange'
export type LibrarySort =
  'added-desc' | 'added-asc' | 'title' | 'artist' | 'year-desc' | 'year-asc' | 'rating'

export interface ServicePref {
  id: string
  enabled: boolean
}

export interface Settings {
  theme: ThemeMode
  soundEffects: boolean
  accent: AccentName
  services: ServicePref[]
  customServices: CustomService[]
  /** Service used by the quick "Open" button. */
  defaultService: string
  /** Use app links (spotify:) instead of web pages where supported. */
  preferDesktopApp: boolean
  /** Two-letter country code for storefront-based services. */
  region: string
  /** Wikipedia language for artist and album summaries. */
  wikiLang: string
  libraryView: 'grid' | 'list'
  librarySort: LibrarySort
  /** Show every recording version in search instead of merging duplicates. */
  showAllVersions: boolean
  /** Fetch genres, links and images after saving an item. */
  enrichOnSave: boolean
  importOrder: LineOrder
  recentSearches: string[]
}

const STORAGE_KEY = 'melora:settings'
export const ACCENTS: AccentName[] = ['blue', 'violet', 'teal', 'orange']

function guessRegion(): string {
  try {
    const locale = new Intl.Locale(navigator.language)
    const region = locale.maximize().region
    if (region && /^[A-Z]{2}$/.test(region)) return region.toLowerCase()
  } catch {
    // ignore
  }
  return 'us'
}

function guessWikiLang(): string {
  try {
    const lang = navigator.language.split('-')[0]?.toLowerCase()
    if (lang && /^[a-z]{2,3}$/.test(lang)) return lang
  } catch {
    // ignore
  }
  return 'en'
}

export function defaultSettings(): Settings {
  return {
    theme: 'dark',
    soundEffects: true,
    accent: 'violet',
    services: BUILTIN_SERVICES.map((s) => ({ id: s.id, enabled: s.defaultEnabled })),
    customServices: [],
    defaultService: 'spotify',
    preferDesktopApp: Boolean((globalThis as { MeloraAndroid?: unknown }).MeloraAndroid),
    region: guessRegion(),
    wikiLang: guessWikiLang(),
    libraryView: 'grid',
    librarySort: 'added-desc',
    showAllVersions: false,
    enrichOnSave: true,
    importOrder: 'artist-title',
    recentSearches: [],
  }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
}

/** Merges stored (possibly old or hand-edited) settings with the defaults. */
export function normalizeSettings(raw: unknown): Settings {
  const d = defaultSettings()
  if (!isRecord(raw)) return d
  const pick = <K extends keyof Settings>(key: K, valid: (v: unknown) => boolean): Settings[K] =>
    valid(raw[key]) ? (raw[key] as Settings[K]) : d[key]

  const customServices = Array.isArray(raw.customServices)
    ? raw.customServices.filter(
        (c): c is CustomService =>
          isRecord(c) &&
          typeof c.id === 'string' &&
          typeof c.name === 'string' &&
          typeof c.template === 'string' &&
          isValidTemplate(c.template) &&
          typeof c.color === 'string',
      )
    : []

  // Keep the user's order, drop unknown ids and append services added in newer versions.
  const known = new Set(BUILTIN_SERVICES.map((s) => s.id))
  const services: ServicePref[] = []
  if (Array.isArray(raw.services)) {
    for (const s of raw.services) {
      if (
        isRecord(s) &&
        typeof s.id === 'string' &&
        known.has(s.id) &&
        !services.some((x) => x.id === s.id)
      ) {
        services.push({ id: s.id, enabled: s.enabled !== false })
      }
    }
  }
  for (const def of d.services) if (!services.some((s) => s.id === def.id)) services.push(def)

  const serviceIds = new Set([...services.map((s) => s.id), ...customServices.map((c) => c.id)])

  return {
    theme: pick('theme', (v) => v === 'system' || v === 'light' || v === 'dark'),
    soundEffects: pick('soundEffects', (v) => typeof v === 'boolean'),
    accent: pick('accent', (v) => ACCENTS.includes(v as AccentName)),
    services,
    customServices,
    defaultService:
      typeof raw.defaultService === 'string' && serviceIds.has(raw.defaultService)
        ? raw.defaultService
        : d.defaultService,
    preferDesktopApp: pick('preferDesktopApp', (v) => typeof v === 'boolean'),
    region: pick('region', (v) => typeof v === 'string' && /^[a-z]{2}$/.test(v)),
    wikiLang: pick('wikiLang', (v) => typeof v === 'string' && /^[a-z]{2,3}(-[a-z]+)?$/.test(v)),
    libraryView: pick('libraryView', (v) => v === 'grid' || v === 'list'),
    librarySort: pick('librarySort', (v) =>
      ['added-desc', 'added-asc', 'title', 'artist', 'year-desc', 'year-asc', 'rating'].includes(
        v as string,
      ),
    ),
    showAllVersions: pick('showAllVersions', (v) => typeof v === 'boolean'),
    enrichOnSave: pick('enrichOnSave', (v) => typeof v === 'boolean'),
    importOrder: pick('importOrder', (v) => v === 'artist-title' || v === 'title-artist'),
    recentSearches: Array.isArray(raw.recentSearches)
      ? raw.recentSearches.filter((s): s is string => typeof s === 'string').slice(0, 12)
      : [],
  }
}

function load(): Settings {
  try {
    const raw = localStorage.getItem(STORAGE_KEY)
    return normalizeSettings(raw ? JSON.parse(raw) : {})
  } catch {
    return defaultSettings()
  }
}

let current: Settings = load()
const listeners = new Set<() => void>()

function emit(): void {
  for (const listener of listeners) listener()
}

export function getSettings(): Settings {
  return current
}

export function updateSettings(
  patch: Partial<Settings> | ((s: Settings) => Partial<Settings>),
): void {
  const next = typeof patch === 'function' ? patch(current) : patch
  current = normalizeSettings({ ...current, ...next })
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(current))
  } catch {
    // storage full or unavailable; settings still apply for this session
  }
  emit()
}

export function resetSettings(): void {
  current = defaultSettings()
  try {
    localStorage.removeItem(STORAGE_KEY)
  } catch {
    // ignore
  }
  emit()
}

export function subscribeSettings(listener: () => void): () => void {
  listeners.add(listener)
  return () => listeners.delete(listener)
}

if (typeof window !== 'undefined') {
  // Keep several open tabs in sync.
  window.addEventListener('storage', (event) => {
    if (event.key === STORAGE_KEY) {
      current = load()
      emit()
    }
  })
}

export function useSettings(): Settings {
  return useSyncExternalStore(subscribeSettings, getSettings, getSettings)
}

export function rememberSearch(query: string): void {
  const q = query.trim()
  if (q.length < 2) return
  updateSettings((s) => ({
    recentSearches: [
      q,
      ...s.recentSearches.filter((x) => x.toLowerCase() !== q.toLowerCase()),
    ].slice(0, 12),
  }))
}
