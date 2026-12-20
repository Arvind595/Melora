import { db } from './db'
import { formatDuration, yearOf } from './format'
import { getSettings, normalizeSettings, updateSettings, type Settings } from './settings'
import {
  ITEM_TYPES,
  itemKey,
  musicBrainzUrl,
  type CollectionItem,
  type ItemType,
  type MusicList,
} from './types'

/** JSON backup (full fidelity) and CSV / text export. */

export const BACKUP_FORMAT = 'melora-backup'
export const BACKUP_VERSION = 1

export interface BackupFile {
  format: typeof BACKUP_FORMAT
  version: number
  exportedAt: string
  items: CollectionItem[]
  lists: MusicList[]
  settings?: Partial<Settings>
}

export async function createBackup(includeSettings = true): Promise<BackupFile> {
  const [items, lists] = await Promise.all([db.items.toArray(), db.lists.toArray()])
  const settings = includeSettings ? { ...getSettings(), recentSearches: [] } : undefined
  return {
    format: BACKUP_FORMAT,
    version: BACKUP_VERSION,
    exportedAt: new Date().toISOString(),
    items,
    lists,
    ...(settings ? { settings } : {}),
  }
}

const MBID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

function isRecord(v: unknown): v is Record<string, unknown> {
  return typeof v === 'object' && v !== null && !Array.isArray(v)
}

function strings(v: unknown): string[] {
  return Array.isArray(v) ? v.filter((x): x is string => typeof x === 'string') : []
}

function optionalString(v: unknown): string | undefined {
  return typeof v === 'string' ? v : undefined
}

function finiteNumber(v: unknown): number | undefined {
  return typeof v === 'number' && Number.isFinite(v) ? v : undefined
}

function timestamp(v: unknown): number | undefined {
  return typeof v === 'number' && Math.abs(v) <= 8.64e15 ? v : undefined
}

/** Validates one item from a backup, filling defaults. Returns undefined if unusable. */
export function sanitizeItem(raw: unknown): CollectionItem | undefined {
  if (!isRecord(raw)) return undefined
  const type = raw.type as ItemType
  if (!ITEM_TYPES.includes(type)) return undefined
  if (typeof raw.mbid !== 'string' || !MBID.test(raw.mbid)) return undefined
  if (typeof raw.title !== 'string' || !raw.title.trim()) return undefined
  const mbid = raw.mbid.toLowerCase()
  const addedAt = timestamp(raw.addedAt) ?? Date.now()
  const links: Record<string, string> = {}
  if (isRecord(raw.links)) {
    for (const [k, v] of Object.entries(raw.links))
      if (typeof v === 'string' && /^https?:/i.test(v)) links[k] = v
  }
  const customLinks = Array.isArray(raw.customLinks)
    ? raw.customLinks
        .filter(
          (l): l is { label: string; url: string } =>
            isRecord(l) && typeof l.url === 'string' && /^https?:/i.test(l.url),
        )
        .map((l) => ({ label: typeof l.label === 'string' ? l.label : '', url: l.url }))
    : []
  const base = {
    mbid,
    key: itemKey(type, mbid),
    title: raw.title.trim(),
    disambiguation: optionalString(raw.disambiguation),
    genres: strings(raw.genres),
    tags: [
      ...new Set(
        strings(raw.tags)
          .map((t) => t.trim().toLowerCase())
          .filter(Boolean),
      ),
    ],
    rating: Math.max(0, Math.min(5, Math.round(finiteNumber(raw.rating) ?? 0))),
    notes: optionalString(raw.notes) ?? '',
    links,
    customLinks,
    addedAt,
    updatedAt: timestamp(raw.updatedAt) ?? addedAt,
    enrichedAt: timestamp(raw.enrichedAt),
  }
  if (type === 'artist') {
    const lifeSpan = isRecord(raw.lifeSpan) ? raw.lifeSpan : undefined
    return {
      ...base,
      type,
      sortName: optionalString(raw.sortName),
      artistType: optionalString(raw.artistType),
      country: optionalString(raw.country),
      area: optionalString(raw.area),
      beginArea: optionalString(raw.beginArea),
      imageUrl: optionalString(raw.imageUrl),
      lifeSpan: lifeSpan && {
        begin: optionalString(lifeSpan.begin),
        end: optionalString(lifeSpan.end),
        ended: typeof lifeSpan.ended === 'boolean' ? lifeSpan.ended : undefined,
      },
    }
  }
  const release = {
    ...base,
    artistCredit: optionalString(raw.artistCredit) ?? '',
    artists: Array.isArray(raw.artists)
      ? raw.artists.filter(
          (a): a is { id: string; name: string } =>
            isRecord(a) && typeof a.id === 'string' && typeof a.name === 'string',
        )
      : [],
    date: optionalString(raw.date),
    releaseMbid: optionalString(raw.releaseMbid),
  }
  if (type === 'release-group') {
    return {
      ...release,
      type,
      primaryType: optionalString(raw.primaryType),
      secondaryTypes: strings(raw.secondaryTypes),
      releaseCount: finiteNumber(raw.releaseCount),
    }
  }
  return {
    ...release,
    type,
    album: optionalString(raw.album),
    albumMbid: optionalString(raw.albumMbid),
    albumType: optionalString(raw.albumType),
    lengthMs: finiteNumber(raw.lengthMs),
    isrcs: Array.isArray(raw.isrcs) ? strings(raw.isrcs) : undefined,
    video: typeof raw.video === 'boolean' ? raw.video : undefined,
  }
}

export function sanitizeList(raw: unknown): MusicList | undefined {
  if (
    !isRecord(raw) ||
    typeof raw.id !== 'string' ||
    !raw.id.trim() ||
    typeof raw.name !== 'string' ||
    !Array.isArray(raw.itemKeys)
  ) {
    return undefined
  }
  const now = Date.now()
  return {
    id: raw.id,
    name: raw.name.trim() || 'Untitled set',
    description: typeof raw.description === 'string' ? raw.description : '',
    group: typeof raw.group === 'string' ? raw.group.trim().slice(0, 40) : '',
    color:
      typeof raw.color === 'string' && /^#[0-9a-f]{6}$/i.test(raw.color) ? raw.color : '#7048e8',
    itemKeys: [...new Set(strings(raw.itemKeys))],
    createdAt: timestamp(raw.createdAt) ?? now,
    updatedAt: timestamp(raw.updatedAt) ?? now,
  }
}

export type ParseResult =
  { ok: true; backup: BackupFile; skipped: number } | { ok: false; error: string }

export function parseBackup(text: string): ParseResult {
  let data: unknown
  try {
    data = JSON.parse(text)
  } catch {
    return { ok: false, error: 'This file is not valid JSON.' }
  }
  if (!isRecord(data) || (data.format !== BACKUP_FORMAT && data.format !== 'melodex-backup')) {
    return { ok: false, error: 'This is not a Melora backup file.' }
  }
  if (typeof data.version === 'number' && data.version > BACKUP_VERSION) {
    return { ok: false, error: 'This backup was made by a newer version of Melora.' }
  }
  if (data.version !== BACKUP_VERSION || !Array.isArray(data.items) || !Array.isArray(data.lists)) {
    return { ok: false, error: 'This backup is incomplete or has an invalid format.' }
  }
  const items = data.items.map(sanitizeItem).filter((i): i is CollectionItem => !!i)
  const lists = data.lists.map(sanitizeList).filter((l): l is MusicList => !!l)
  return {
    ok: true,
    skipped: data.items.length - items.length + data.lists.length - lists.length,
    backup: {
      format: BACKUP_FORMAT,
      version: data.version,
      exportedAt: typeof data.exportedAt === 'string' ? data.exportedAt : '',
      items,
      lists,
      settings: isRecord(data.settings) ? (data.settings as Partial<Settings>) : undefined,
    },
  }
}

export interface ImportSummary {
  added: number
  updated: number
  unchanged: number
  lists: number
}

/**
 * merge: keeps everything you have; for items in both, the most recently
 * edited version wins and tags are combined. replace: the backup becomes
 * your whole collection.
 */
export async function importBackup(
  backup: BackupFile,
  mode: 'merge' | 'replace',
  applySettings = false,
): Promise<ImportSummary> {
  if (!Array.isArray(backup.items) || !Array.isArray(backup.lists)) {
    throw new Error('This backup is incomplete or has an invalid format.')
  }
  const summary: ImportSummary = { added: 0, updated: 0, unchanged: 0, lists: 0 }
  await db.transaction('rw', db.items, db.lists, async () => {
    if (mode === 'replace') {
      await db.items.clear()
      await db.lists.clear()
      await db.items.bulkPut(backup.items)
      await db.lists.bulkPut(backup.lists)
      summary.added = backup.items.length
      summary.lists = backup.lists.length
      return
    }
    const stored = await db.items.bulkGet(backup.items.map((i) => i.key))
    const existing = new Map<string, CollectionItem>()
    for (const item of stored) if (item) existing.set(item.key, item)
    const toPut: CollectionItem[] = []
    for (const incoming of backup.items) {
      const current = existing.get(incoming.key)
      if (!current) {
        toPut.push(incoming)
        summary.added++
        continue
      }
      const newer = incoming.updatedAt > current.updatedAt ? incoming : current
      const tags = [...new Set([...current.tags, ...incoming.tags])]
      const merged = {
        ...newer,
        tags,
        addedAt: Math.min(current.addedAt, incoming.addedAt),
      } as CollectionItem
      if (
        newer === current &&
        tags.length === current.tags.length &&
        merged.addedAt === current.addedAt
      ) {
        summary.unchanged++
      } else {
        toPut.push(merged)
        summary.updated++
      }
    }
    await db.items.bulkPut(toPut)
    for (const list of backup.lists) {
      const current = await db.lists.get(list.id)
      if (!current) await db.lists.put(list)
      else {
        const keys = [
          ...current.itemKeys,
          ...list.itemKeys.filter((k) => !current.itemKeys.includes(k)),
        ]
        await db.lists.put({
          ...current,
          itemKeys: keys,
          updatedAt: Math.max(current.updatedAt, list.updatedAt),
        })
      }
      summary.lists++
    }
  })
  if (applySettings && backup.settings) {
    updateSettings(
      normalizeSettings({
        ...getSettings(),
        ...backup.settings,
        recentSearches: getSettings().recentSearches,
      }),
    )
  }
  return summary
}

function csvCell(value: unknown): string {
  const s = value == null ? '' : String(value)
  return /[",\n\r]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s
}

export function toCsv(items: CollectionItem[]): string {
  const header = [
    'Type',
    'Title',
    'Artist',
    'Album',
    'Year',
    'Length',
    'Rating',
    'Tags',
    'Genres',
    'Notes',
    'Added',
    'MusicBrainz',
  ]
  const rows = items.map((i) => [
    i.type === 'recording' ? 'Song' : i.type === 'release-group' ? 'Album' : 'Artist',
    i.title,
    i.type === 'artist' ? '' : i.artistCredit,
    i.type === 'recording' ? (i.album ?? '') : '',
    i.type === 'artist' ? (yearOf(i.lifeSpan?.begin) ?? '') : (yearOf(i.date) ?? ''),
    i.type === 'recording' ? formatDuration(i.lengthMs) : '',
    i.rating || '',
    i.tags.join('; '),
    i.genres.join('; '),
    i.notes,
    timestamp(i.addedAt) === undefined ? '' : new Date(i.addedAt).toISOString().split('T')[0],
    musicBrainzUrl(i.type, i.mbid),
  ])
  return [header, ...rows].map((r) => r.map(csvCell).join(',')).join('\r\n')
}

/** "Artist - Title" per line; playlist-transfer tools accept this format. */
export function toPlainText(items: CollectionItem[]): string {
  return items
    .map((i) => (i.type === 'artist' ? i.title : `${i.artistCredit} - ${i.title}`))
    .join('\n')
}

export function backupFileName(date = new Date(), label = 'backup'): string {
  return `melora-${label}-${date.toISOString().slice(0, 10)}.json`
}

/** A backup holding some items (and optionally their set); importing it merges them back in. */
export function createSetBackup(list: MusicList | undefined, items: CollectionItem[]): BackupFile {
  return {
    format: BACKUP_FORMAT,
    version: BACKUP_VERSION,
    exportedAt: new Date().toISOString(),
    items,
    lists: list ? [list] : [],
  }
}
