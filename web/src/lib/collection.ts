import { db } from './db'
import { mapArtist, mapRecording, mapReleaseGroup } from './musicbrainz/mappers'
import { getArtist, getRecording, getReleaseGroup, type RequestOptions } from './musicbrainz/api'
import { linksFromRelations } from './services'
import { makeId } from './text'
import {
  itemKey,
  type CollectionItem,
  type CustomLink,
  type MusicEntity,
  type MusicList,
} from './types'
import { getWikiSummary } from './wiki'

/** All writes to the saved collection go through these functions. */

const TRANSIENT_KEYS = ['score', 'versions', 'versionIds'] as const

function stripTransient(entity: MusicEntity): MusicEntity {
  const copy: Record<string, unknown> = { ...entity }
  for (const key of TRANSIENT_KEYS) delete copy[key]
  return copy as unknown as MusicEntity
}

/** Keeps richer existing values when a sparse search result is saved again. */
function mergeEntity(existing: CollectionItem | undefined, incoming: MusicEntity): MusicEntity {
  if (!existing) return incoming
  const merged: Record<string, unknown> = { ...existing }
  for (const [key, value] of Object.entries(incoming)) {
    const empty =
      value === undefined || value === '' || (Array.isArray(value) && value.length === 0)
    if (!empty) merged[key] = value
  }
  return merged as unknown as MusicEntity
}

export function normalizeTag(tag: string): string {
  return tag.trim().replace(/\s+/g, ' ').toLowerCase().slice(0, 40)
}

export async function saveEntity(
  entity: MusicEntity,
  init: { tags?: string[]; rating?: number; notes?: string } = {},
): Promise<CollectionItem> {
  const key = itemKey(entity.type, entity.mbid)
  const now = Date.now()
  return db.transaction('rw', db.items, async () => {
    const existing = await db.items.get(key)
    const item = {
      ...mergeEntity(existing, stripTransient(entity)),
      key,
      tags: [
        ...new Set([
          ...(existing?.tags ?? []),
          ...(init.tags ?? []).map(normalizeTag).filter(Boolean),
        ]),
      ],
      rating: existing?.rating ?? Math.max(0, Math.min(5, init.rating ?? 0)),
      notes: existing?.notes ?? init.notes ?? '',
      links: existing?.links ?? {},
      customLinks: existing?.customLinks ?? [],
      addedAt: existing?.addedAt ?? now,
      updatedAt: now,
      enrichedAt: existing?.enrichedAt,
    } as CollectionItem
    await db.items.put(item)
    return item
  })
}

export async function saveEntities(
  entities: MusicEntity[],
  init: { tags?: string[] } = {},
): Promise<string[]> {
  return db.transaction('rw', db.items, async () => {
    const keys = new Set<string>()
    for (const entity of entities) keys.add((await saveEntity(entity, init)).key)
    return [...keys]
  })
}

export async function updateItem(
  key: string,
  patch: Partial<Pick<CollectionItem, 'tags' | 'rating' | 'notes' | 'customLinks'>>,
): Promise<void> {
  const clean: Record<string, unknown> = { ...patch, updatedAt: Date.now() }
  if (patch.tags) clean.tags = [...new Set(patch.tags.map(normalizeTag).filter(Boolean))]
  if (patch.rating !== undefined) clean.rating = Math.max(0, Math.min(5, Math.round(patch.rating)))
  await patchItem(key, clean)
}

export interface RemovalSnapshot {
  items: CollectionItem[]
  lists: ListRemoval[]
}

interface ListRemoval {
  id: string
  entries: Array<{ key: string; index: number }>
}

function removedEntries(list: MusicList, keys: Set<string>): ListRemoval {
  return {
    id: list.id,
    entries: list.itemKeys.flatMap((key, index) => (keys.has(key) ? [{ key, index }] : [])),
  }
}

/** Removes items (and their list entries). Returns what is needed to undo. */
export async function removeItems(keys: string[]): Promise<RemovalSnapshot> {
  const keySet = new Set(keys)
  return db.transaction('rw', db.items, db.lists, async () => {
    const items = (await db.items.bulkGet(keys)).filter((i): i is CollectionItem => !!i)
    const lists = await db.lists.filter((l) => l.itemKeys.some((k) => keySet.has(k))).toArray()
    await db.items.bulkDelete(keys)
    const now = Date.now()
    await db.lists.bulkPut(
      lists.map((l) => ({
        ...l,
        itemKeys: l.itemKeys.filter((k) => !keySet.has(k)),
        updatedAt: now,
      })),
    )
    return { items, lists: lists.map((list) => removedEntries(list, keySet)) }
  })
}

export async function restoreSnapshot(snapshot: RemovalSnapshot): Promise<void> {
  await db.transaction('rw', db.items, db.lists, async () => {
    const currentItems = await db.items.bulkGet(snapshot.items.map((item) => item.key))
    await db.items.bulkPut(snapshot.items.filter((_, index) => !currentItems[index]))
    for (const removal of snapshot.lists) {
      const list = await db.lists.get(removal.id)
      if (!list) continue
      const members = await db.items.bulkGet(removal.entries.map((entry) => entry.key))
      const itemKeys = [...list.itemKeys]
      removal.entries.forEach(({ key, index }, entryIndex) => {
        if (members[entryIndex] && !itemKeys.includes(key)) itemKeys.splice(index, 0, key)
      })
      if (itemKeys.length !== list.itemKeys.length) {
        await db.lists.update(list.id, { itemKeys, updatedAt: Date.now() })
      }
    }
  })
}

export async function addTags(keys: string[], tags: string[]): Promise<void> {
  const clean = tags.map(normalizeTag).filter(Boolean)
  if (!clean.length) return
  const now = Date.now()
  await db.items
    .where('key')
    .anyOf(keys)
    .modify((item) => {
      item.tags = [...new Set([...item.tags, ...clean])]
      item.updatedAt = now
    })
}

export async function removeTag(keys: string[], tag: string): Promise<void> {
  const now = Date.now()
  await db.items
    .where('key')
    .anyOf(keys)
    .modify((item) => {
      item.tags = item.tags.filter((t) => t !== tag)
      item.updatedAt = now
    })
}

export async function renameTag(from: string, to: string): Promise<number> {
  const target = normalizeTag(to)
  if (!target || target === from) return 0
  const now = Date.now()
  return db.items
    .where('tags')
    .equals(from)
    .modify((item) => {
      item.tags = [...new Set(item.tags.map((t) => (t === from ? target : t)))]
      item.updatedAt = now
    })
}

export async function deleteTag(tag: string): Promise<number> {
  const now = Date.now()
  return db.items
    .where('tags')
    .equals(tag)
    .modify((item) => {
      item.tags = item.tags.filter((t) => t !== tag)
      item.updatedAt = now
    })
}

export async function setCustomLinks(key: string, links: CustomLink[]): Promise<void> {
  await updateItem(key, { customLinks: links.filter((l) => /^https?:\/\//i.test(l.url)) })
}

// ------------------------------------------------------------------ lists

export const LIST_COLORS = [
  '#e8590c',
  '#c2255c',
  '#7048e8',
  '#1c7ed6',
  '#0c8599',
  '#2b8a3e',
  '#e67700',
  '#495057',
]

export function normalizeGroup(group: string): string {
  const g = group.trim().replace(/\s+/g, ' ').slice(0, 40)
  return g ? g.charAt(0).toLocaleUpperCase() + g.slice(1) : ''
}

export async function createList(
  name: string,
  description = '',
  itemKeys: string[] = [],
  group = '',
): Promise<MusicList> {
  const now = Date.now()
  const count = await db.lists.count()
  const list: MusicList = {
    id: makeId('list-'),
    name: name.trim() || 'Untitled set',
    description: description.trim(),
    group: normalizeGroup(group),
    color: LIST_COLORS[count % LIST_COLORS.length],
    itemKeys: [...new Set(itemKeys)],
    createdAt: now,
    updatedAt: now,
  }
  await db.lists.add(list)
  return list
}

/** Ready-made mood sets, created in one go from the Sets page. */
export const MOOD_PRESETS = [
  'Chill',
  'Happy',
  'Focus',
  'Workout',
  'Party',
  'Romantic',
  'Sad',
  'Devotional',
]

export async function createPresetSets(names: string[], group: string): Promise<number> {
  const existing = await db.lists.toArray()
  const taken = new Set(existing.map((l) => l.name.toLowerCase()))
  let created = 0
  for (const name of names) {
    if (taken.has(name.toLowerCase())) continue
    await createList(name, '', [], group)
    created++
  }
  return created
}

export async function updateList(
  id: string,
  patch: Partial<Pick<MusicList, 'name' | 'description' | 'color' | 'group'>>,
): Promise<void> {
  const clean = { ...patch, updatedAt: Date.now() }
  if (patch.group !== undefined) clean.group = normalizeGroup(patch.group)
  await db.lists.update(id, clean)
}

/** Adds the item to the set, or removes it if it is already there. Returns true if now in the set. */
export async function toggleInList(id: string, key: string): Promise<boolean> {
  return db.transaction('rw', db.lists, async () => {
    const list = await db.lists.get(id)
    if (!list) return false
    const has = list.itemKeys.includes(key)
    await db.lists.update(id, {
      itemKeys: has ? list.itemKeys.filter((k) => k !== key) : [...list.itemKeys, key],
      updatedAt: Date.now(),
    })
    return !has
  })
}

export async function deleteList(id: string): Promise<MusicList | undefined> {
  const list = await db.lists.get(id)
  await db.lists.delete(id)
  return list
}

export async function restoreList(list: MusicList): Promise<void> {
  await db.lists.put(list)
}

export async function addToList(id: string, keys: string[]): Promise<number> {
  return db.transaction('rw', db.lists, async () => {
    const list = await db.lists.get(id)
    if (!list) return 0
    const existing = new Set(list.itemKeys)
    const fresh = [...new Set(keys)].filter((k) => !existing.has(k))
    if (fresh.length) {
      await db.lists.update(id, { itemKeys: [...list.itemKeys, ...fresh], updatedAt: Date.now() })
    }
    return fresh.length
  })
}

export async function removeFromList(
  id: string,
  keys: string[],
): Promise<RemovalSnapshot | undefined> {
  const drop = new Set(keys)
  return db.transaction('rw', db.lists, async () => {
    const list = await db.lists.get(id)
    if (!list) return
    const removal = removedEntries(list, drop)
    if (!removal.entries.length) return
    await db.lists.update(id, {
      itemKeys: list.itemKeys.filter((k) => !drop.has(k)),
      updatedAt: Date.now(),
    })
    return { items: [], lists: [removal] }
  })
}

export async function moveInList(id: string, from: number, to: number): Promise<void> {
  await db.transaction('rw', db.lists, async () => {
    const list = await db.lists.get(id)
    if (!list) return
    const keys = [...list.itemKeys]
    if (from < 0 || from >= keys.length || to < 0 || to >= keys.length) return
    const [moved] = keys.splice(from, 1)
    keys.splice(to, 0, moved)
    await db.lists.update(id, { itemKeys: keys, updatedAt: Date.now() })
  })
}

// ------------------------------------------------------------- enrichment

/**
 * Fills in genres, direct service links and (for artists) a Wikipedia image
 * after an item is saved. Runs at low priority so searches stay responsive.
 */
export async function enrichItem(
  key: string,
  wikiLang = 'en',
  options: RequestOptions = {},
): Promise<void> {
  const item = await db.items.get(key)
  if (!item) return
  const request: RequestOptions = { priority: -5, ...options }
  const patch: Record<string, unknown> = { enrichedAt: Date.now() }

  if (item.type === 'recording') {
    const raw = await getRecording(item.mbid, request)
    const fresh = mapRecording(raw)
    patch.genres = fresh.genres.length ? fresh.genres : item.genres
    patch.isrcs = fresh.isrcs ?? item.isrcs
    patch.links = linksFromRelations(raw.relations).services
    if (!item.albumMbid && fresh.albumMbid) {
      patch.albumMbid = fresh.albumMbid
      patch.album = fresh.album
      patch.releaseMbid = fresh.releaseMbid
    }
  } else if (item.type === 'release-group') {
    const raw = await getReleaseGroup(item.mbid, request)
    const fresh = mapReleaseGroup(raw)
    patch.genres = fresh.genres.length ? fresh.genres : item.genres
    patch.links = linksFromRelations(raw.relations).services
    patch.releaseMbid = item.releaseMbid ?? fresh.releaseMbid
  } else {
    const raw = await getArtist(item.mbid, request)
    const fresh = mapArtist(raw)
    patch.genres = fresh.genres.length ? fresh.genres : item.genres
    patch.links = linksFromRelations(raw.relations).services
    try {
      const wiki = await getWikiSummary(raw.relations, wikiLang, { priority: -5 })
      if (wiki?.thumbnail) patch.imageUrl = wiki.thumbnail
    } catch {
      // the image is optional
    }
  }
  await patchItem(key, patch)
}

/** Shallow-merges fields into a stored item (no-op if it was deleted meanwhile). */
async function patchItem(key: string, patch: Record<string, unknown>): Promise<void> {
  await db.items
    .where('key')
    .equals(key)
    .modify((item) => {
      Object.assign(item, patch)
    })
}
