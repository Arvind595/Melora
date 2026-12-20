import { useEffect, useState, useSyncExternalStore } from 'react'
import { mbQueue } from '../lib/musicbrainz/api'

export function useDebouncedValue<T>(value: T, delay: number): T {
  const [debounced, setDebounced] = useState(value)
  useEffect(() => {
    const t = setTimeout(() => setDebounced(value), delay)
    return () => clearTimeout(t)
  }, [value, delay])
  return debounced
}

export function useDocumentTitle(title: string | undefined): void {
  useEffect(() => {
    document.title = title ? `${title} | Melora` : 'Melora'
  }, [title])
}

export function useMediaQuery(query: string): boolean {
  return useSyncExternalStore(
    (onChange) => {
      const mql = window.matchMedia(query)
      mql.addEventListener('change', onChange)
      return () => mql.removeEventListener('change', onChange)
    },
    () => window.matchMedia(query).matches,
    () => false,
  )
}

let pending = 0
const pendingListeners = new Set<() => void>()
mbQueue.subscribe((n) => {
  pending = n
  for (const l of pendingListeners) l()
})

/** Number of MusicBrainz requests waiting for their one-per-second slot. */
export function useQueuePending(): number {
  return useSyncExternalStore(
    (onChange) => {
      pendingListeners.add(onChange)
      return () => pendingListeners.delete(onChange)
    },
    () => pending,
    () => 0,
  )
}
