import { db } from './db'

/**
 * Two-level cache for API responses: an in-memory LRU for instant repeats and
 * IndexedDB so searches stay fast across visits.
 */
const MAX_MEMORY = 300
const memory = new Map<string, { value: unknown; expiresAt: number }>()

export const HOUR = 3600 * 1000
export const DAY = 24 * HOUR

function remember(key: string, value: unknown, expiresAt: number): void {
  memory.delete(key)
  memory.set(key, { value, expiresAt })
  if (memory.size > MAX_MEMORY) {
    const oldest = memory.keys().next().value
    if (oldest !== undefined) memory.delete(oldest)
  }
}

export async function cacheGet<T>(key: string): Promise<T | undefined> {
  const now = Date.now()
  const hit = memory.get(key)
  if (hit) {
    if (hit.expiresAt > now) {
      remember(key, hit.value, hit.expiresAt)
      return hit.value as T
    }
    memory.delete(key)
  }
  try {
    const row = await db.cache.get(key)
    if (row && row.expiresAt > now) {
      remember(key, row.value, row.expiresAt)
      return row.value as T
    }
  } catch {
    // IndexedDB can be unavailable (private mode in some browsers); memory still works.
  }
  return undefined
}

export async function cacheSet(key: string, value: unknown, ttlMs: number): Promise<void> {
  const expiresAt = Date.now() + ttlMs
  remember(key, value, expiresAt)
  try {
    await db.cache.put({ key, value, expiresAt })
  } catch {
    // ignore
  }
}

/** Returns the cached value or loads, stores and returns a fresh one. */
export async function cached<T>(key: string, ttlMs: number, load: () => Promise<T>): Promise<T> {
  const hit = await cacheGet<T>(key)
  if (hit !== undefined) return hit
  const value = await load()
  await cacheSet(key, value, ttlMs)
  return value
}

export async function pruneCache(): Promise<void> {
  try {
    await db.cache.where('expiresAt').below(Date.now()).delete()
  } catch {
    // ignore
  }
}

export async function clearCache(): Promise<void> {
  memory.clear()
  try {
    await db.cache.clear()
  } catch {
    // ignore
  }
}

export async function cacheCount(): Promise<number> {
  try {
    return await db.cache.count()
  } catch {
    return 0
  }
}
