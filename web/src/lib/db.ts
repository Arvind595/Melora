import Dexie, { type EntityTable } from 'dexie'
import type { CacheEntry, CollectionItem, MusicList } from './types'

/**
 * IndexedDB database. Everything the user saves lives here, in their browser.
 * Bump the version and add an upgrade step when the schema changes.
 */
export const db = new Dexie('melora') as Dexie & {
  items: EntityTable<CollectionItem, 'key'>
  lists: EntityTable<MusicList, 'id'>
  cache: EntityTable<CacheEntry, 'key'>
}

db.version(1).stores({
  items: 'key, type, mbid, addedAt, updatedAt, rating, *tags',
  lists: 'id, name, createdAt, updatedAt',
  cache: 'key, expiresAt',
})

db.version(2).upgrade((transaction) =>
  transaction
    .table<MusicList>('lists')
    .toCollection()
    .modify((list) => {
      list.itemKeys = [...new Set(list.itemKeys)]
    }),
)

/** Asks the browser not to evict the collection under storage pressure. */
export async function requestPersistentStorage(): Promise<boolean> {
  try {
    if (!navigator.storage?.persist) return false
    if (await navigator.storage.persisted()) return true
    return await navigator.storage.persist()
  } catch {
    return false
  }
}

export async function storageEstimate(): Promise<
  { usage: number; quota: number; persisted: boolean } | undefined
> {
  try {
    if (!navigator.storage?.estimate) return undefined
    const { usage = 0, quota = 0 } = await navigator.storage.estimate()
    const persisted = navigator.storage.persisted ? await navigator.storage.persisted() : false
    return { usage, quota, persisted }
  } catch {
    return undefined
  }
}
