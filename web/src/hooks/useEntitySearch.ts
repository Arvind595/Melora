import { useCallback, useEffect, useRef, useState } from 'react'
import { errorMessage, isAbortError } from '../lib/http'
import {
  searchAlbums,
  searchArtists,
  searchSongs,
  type Page,
  type SearchOptions,
} from '../lib/musicbrainz/api'
import type { BuiltQuery, SearchKind } from '../lib/musicbrainz/query'
import type { AlbumEntity, ArtistEntity, SongEntity } from '../lib/types'

export type EntityFor<K extends SearchKind> = K extends 'recording'
  ? SongEntity
  : K extends 'release-group'
    ? AlbumEntity
    : ArtistEntity

type Searcher<K extends SearchKind> = (
  input: string,
  options: SearchOptions,
) => Promise<Page<EntityFor<K>>>

const SEARCHERS = {
  recording: searchSongs,
  'release-group': searchAlbums,
  artist: searchArtists,
} as unknown as { [K in SearchKind]: Searcher<K> }

export interface SearchState<T> {
  status: 'idle' | 'loading' | 'success' | 'error'
  items: T[]
  total: number
  error?: string
  query?: BuiltQuery
  hasMore: boolean
  loadingMore: boolean
  loadMore: () => void
  retry: () => void
}

interface Internal<T> {
  id: string
  status: SearchState<T>['status']
  items: T[]
  total: number
  nextOffset?: number
  error?: string
  query?: BuiltQuery
  loadingMore: boolean
}

/** Paged MusicBrainz search for one entity type, with abort on change. */
export function useEntitySearch<K extends SearchKind>(
  kind: K,
  input: string,
  options: { limit?: number; enabled?: boolean; artist?: string } = {},
): SearchState<EntityFor<K>> {
  const { limit = 25, enabled = true, artist } = options
  const text = input.trim()
  const [attempt, setAttempt] = useState(0)
  const id = `${kind}|${text}|${artist ?? ''}|${limit}|${attempt}`
  const active = enabled && text.length > 0
  const [state, setState] = useState<Internal<EntityFor<K>>>({
    id: '',
    status: 'idle',
    items: [],
    total: 0,
    loadingMore: false,
  })
  const controllerRef = useRef<AbortController | null>(null)

  useEffect(() => {
    if (!active) return
    const controller = new AbortController()
    controllerRef.current = controller
    SEARCHERS[kind](text, { limit, offset: 0, signal: controller.signal, artist })
      .then((page) => {
        if (controller.signal.aborted) return
        setState({
          id,
          status: 'success',
          items: page.items,
          total: page.total,
          nextOffset: page.nextOffset,
          query: page.query,
          loadingMore: false,
        })
      })
      .catch((error: unknown) => {
        if (controller.signal.aborted || isAbortError(error)) return
        setState({
          id,
          status: 'error',
          items: [],
          total: 0,
          error: errorMessage(error),
          loadingMore: false,
        })
      })
    return () => controller.abort()
  }, [id, kind, text, limit, artist, active])

  const loadMore = useCallback(() => {
    const controller = controllerRef.current
    if (!controller || controller.signal.aborted) return
    if (state.id !== id || state.nextOffset === undefined || state.loadingMore) return
    const offset = state.nextOffset
    setState((s) => ({ ...s, loadingMore: true, error: undefined }))
    SEARCHERS[kind](text, { limit, offset, signal: controller.signal, artist, query: state.query })
      .then((page) => {
        if (controller.signal.aborted) return
        setState((s) =>
          s.id === id
            ? {
                ...s,
                items: [...s.items, ...page.items],
                nextOffset: page.nextOffset,
                loadingMore: false,
              }
            : s,
        )
      })
      .catch((error: unknown) => {
        if (controller.signal.aborted || isAbortError(error)) return
        setState((s) =>
          s.id === id ? { ...s, loadingMore: false, error: errorMessage(error) } : s,
        )
      })
  }, [state.id, state.nextOffset, state.loadingMore, state.query, id, kind, text, limit, artist])

  const retry = useCallback(() => setAttempt((n) => n + 1), [])

  if (!active) {
    return {
      status: 'idle',
      items: [],
      total: 0,
      hasMore: false,
      loadingMore: false,
      loadMore,
      retry,
    }
  }
  if (state.id !== id) {
    return {
      status: 'loading',
      items: [],
      total: 0,
      hasMore: false,
      loadingMore: false,
      loadMore,
      retry,
    }
  }
  return {
    status: state.status,
    items: state.items,
    total: state.total,
    error: state.error,
    query: state.query,
    hasMore: state.nextOffset !== undefined,
    loadingMore: state.loadingMore,
    loadMore,
    retry,
  }
}
