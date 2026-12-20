import { useLiveQuery } from 'dexie-react-hooks'
import { db } from '../lib/db'
import type { CollectionItem, MusicList } from '../lib/types'

const EMPTY_ITEMS: CollectionItem[] = []
const EMPTY_LISTS: MusicList[] = []

/** Every saved item, kept live as the database changes. */
export function useItems(): { items: CollectionItem[]; loaded: boolean } {
  const items = useLiveQuery(() => db.items.toArray(), [])
  return { items: items ?? EMPTY_ITEMS, loaded: items !== undefined }
}

export function useItem(key: string | undefined): CollectionItem | undefined {
  return useLiveQuery(() => (key ? db.items.get(key) : undefined), [key])
}

export function useLists(): { lists: MusicList[]; loaded: boolean } {
  const lists = useLiveQuery(() => db.lists.orderBy('updatedAt').reverse().toArray(), [])
  return { lists: lists ?? EMPTY_LISTS, loaded: lists !== undefined }
}

export function useList(id: string | undefined): { list: MusicList | undefined; loaded: boolean } {
  const result = useLiveQuery(async () => ({ list: id ? await db.lists.get(id) : undefined }), [id])
  return { list: result?.list, loaded: result !== undefined }
}

export function useItemsByKeys(keys: string[]): CollectionItem[] {
  const joined = keys.join('\n')
  const items = useLiveQuery(async () => {
    const found = await db.items.bulkGet(joined ? joined.split('\n') : [])
    return found.filter((i): i is CollectionItem => !!i)
  }, [joined])
  return items ?? EMPTY_ITEMS
}
