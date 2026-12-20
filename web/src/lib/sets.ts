import { itemKey, type CollectionItem, type MusicEntity, type MusicList } from './types'

/** Helpers for sets (the user's own categories). */

type Target = MusicEntity | CollectionItem

/** Suggested names for a set's group. */
export const GROUP_SUGGESTIONS = ['Mood', 'Activity', 'Language', 'Era', 'Occasion', 'Playlist']

export function isSavedItem(t: Target): t is CollectionItem {
  return 'addedAt' in t
}

/** The key a target is (or will be) stored under, preferring a version that is already saved. */
export function targetKey(t: Target, savedKeys: Set<string>): string {
  if (isSavedItem(t)) return t.key
  const ids = t.type === 'recording' && t.versionIds?.length ? t.versionIds : [t.mbid]
  return (
    ids.map((id) => itemKey(t.type, id)).find((k) => savedKeys.has(k)) ?? itemKey(t.type, t.mbid)
  )
}

export function groupSets(lists: MusicList[]): Array<{ group: string; sets: MusicList[] }> {
  const map = new Map<string, MusicList[]>()
  for (const list of lists) {
    const g = list.group ?? ''
    map.set(g, [...(map.get(g) ?? []), list])
  }
  return [...map.entries()]
    .sort(([a], [b]) => (a === '' ? 1 : b === '' ? -1 : a.localeCompare(b)))
    .map(([group, sets]) => ({
      group,
      sets: [...sets].sort((x, y) => x.name.localeCompare(y.name)),
    }))
}
