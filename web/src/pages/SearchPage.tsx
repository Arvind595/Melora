import { History, Lightbulb, X } from 'lucide-react'
import { useEffect, useMemo } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router'
import { ArtistCard, AlbumCard, CardGrid, SongList, SongRow } from '../components/Items'
import { EntityRow } from '../components/EntityRow'
import { Page } from '../components/Page'
import {
  CardSkeletons,
  EmptyState,
  ErrorState,
  RowSkeletons,
  SectionHead,
  Spinner,
} from '../components/States'
import { Tabs, type TabItem } from '../components/Tabs'
import { useDebouncedValue, useQueuePending } from '../hooks/misc'
import { useEntitySearch, type SearchState } from '../hooks/useEntitySearch'
import { useItems } from '../hooks/useLibrary'
import { dedupeSongs } from '../lib/musicbrainz/mappers'
import { rememberSearch, updateSettings, useSettings } from '../lib/settings'
import { matchesQuery } from '../lib/text'
import type { CollectionItem, SongEntity } from '../lib/types'

type Tab = 'all' | 'songs' | 'albums' | 'artists'
const TABS: Tab[] = ['all', 'songs', 'albums', 'artists']

function useSongs(state: SearchState<SongEntity>, showAll: boolean): SongEntity[] {
  return useMemo(() => (showAll ? state.items : dedupeSongs(state.items)), [state.items, showAll])
}

function searchableText(item: CollectionItem): string {
  if (item.type === 'artist') return `${item.title} ${item.sortName ?? ''}`
  if (item.type === 'recording')
    return `${item.title} ${item.artistCredit} ${item.album ?? ''} ${item.tags.join(' ')}`
  return `${item.title} ${item.artistCredit} ${item.tags.join(' ')}`
}

function LoadMore({ state }: { state: SearchState<unknown> }) {
  if (state.error && state.items.length)
    return <ErrorState message={state.error} onRetry={state.loadMore} />
  if (!state.hasMore) return null
  return (
    <div className="load-more">
      <button type="button" className="btn" onClick={state.loadMore} disabled={state.loadingMore}>
        {state.loadingMore ? <Spinner label="Loading more" /> : null}
        {state.loadingMore ? 'Loading' : 'Show more'}
      </button>
    </div>
  )
}

function Interpretation({ state }: { state: SearchState<unknown> }) {
  const q = state.query
  if (!q?.artist) return null
  return (
    <p className="interp">
      Searching for {q.title ? <strong>{q.title}</strong> : 'anything'} by{' '}
      <strong>{q.artist}</strong>
    </p>
  )
}

function SearchHome() {
  const { recentSearches } = useSettings()
  const navigate = useNavigate()
  return (
    <div className="search-home">
      {recentSearches.length > 0 && (
        <section aria-labelledby="recent-searches">
          <SectionHead title="Recent searches" id="recent-searches">
            <button
              type="button"
              className="link-btn"
              onClick={() => updateSettings({ recentSearches: [] })}
            >
              Clear
            </button>
          </SectionHead>
          <ul className="chip-row">
            {recentSearches.map((q) => (
              <li key={q} className="chip-pair">
                <button
                  type="button"
                  className="chip"
                  onClick={() => navigate(`/search?q=${encodeURIComponent(q)}`)}
                >
                  <History size={14} aria-hidden />
                  {q}
                </button>
                <button
                  type="button"
                  className="chip-pair__x"
                  aria-label={`Forget “${q}”`}
                  onClick={() =>
                    updateSettings((s) => ({
                      recentSearches: s.recentSearches.filter((x) => x !== q),
                    }))
                  }
                >
                  <X size={12} aria-hidden />
                </button>
              </li>
            ))}
          </ul>
        </section>
      )}
      <aside className="tip">
        <Lightbulb size={18} aria-hidden />
        <p>
          Type a word to search everything. To narrow it down, use <kbd>Artist - Song</kbd>, for
          example{' '}
          <Link
            className="inline-link"
            to={`/search?q=${encodeURIComponent('Queen - Bohemian Rhapsody')}&type=songs`}
          >
            Queen - Bohemian Rhapsody
          </Link>
          .
        </p>
      </aside>
    </div>
  )
}

function SongResults({
  state,
  limit,
  showAll,
}: {
  state: SearchState<SongEntity>
  limit?: number
  showAll: boolean
}) {
  const songs = useSongs(state, showAll)
  if (state.status === 'loading') return <RowSkeletons count={limit ? Math.min(limit, 5) : 8} />
  if (state.status === 'error' && !state.items.length)
    return <ErrorState message={state.error ?? ''} onRetry={state.retry} />
  if (!songs.length) return <p className="muted">No songs found.</p>
  return (
    <SongList label="Songs">
      {(limit ? songs.slice(0, limit) : songs).map((s) => (
        <SongRow key={s.mbid} song={s} />
      ))}
    </SongList>
  )
}

export function SearchPage() {
  const [params, setParams] = useSearchParams()
  const q = (params.get('q') ?? '').trim()
  const rawTab = params.get('type') as Tab | null
  const tab: Tab = rawTab && TABS.includes(rawTab) ? rawTab : 'all'
  const settings = useSettings()
  const pending = useQueuePending()
  const { items } = useItems()

  // Requests start in display order, one per second: songs, then artists, then albums.
  const songs = useEntitySearch('recording', q, { enabled: tab === 'all' || tab === 'songs' })
  const artists = useEntitySearch('artist', q, { enabled: tab === 'all' || tab === 'artists' })
  const albums = useEntitySearch('release-group', q, { enabled: tab === 'all' || tab === 'albums' })
  const dedupedSongs = useSongs(songs, settings.showAllVersions)

  // Remember a query once the user has paused on it.
  const settled = useDebouncedValue(q, 2500)
  useEffect(() => {
    if (settled) rememberSearch(settled)
  }, [settled])

  const local = useMemo(
    () =>
      q.length >= 2 ? items.filter((i) => matchesQuery(searchableText(i), q)).slice(0, 8) : [],
    [items, q],
  )

  const setTab = (next: Tab) => {
    const p = new URLSearchParams(params)
    if (next === 'all') p.delete('type')
    else p.set('type', next)
    setParams(p, { replace: true })
  }

  const count = (s: SearchState<unknown>) => (s.status === 'success' ? s.total : undefined)
  const tabs: TabItem<Tab>[] = [
    { value: 'all', label: 'All' },
    { value: 'songs', label: 'Songs', count: count(songs) },
    { value: 'albums', label: 'Albums', count: count(albums) },
    { value: 'artists', label: 'Artists', count: count(artists) },
  ]

  const allDone = [songs, albums, artists].every((s) => s.status !== 'loading')
  const nothing =
    allDone &&
    songs.status === 'success' &&
    albums.status === 'success' &&
    artists.status === 'success' &&
    !songs.items.length &&
    !albums.items.length &&
    !artists.items.length &&
    !local.length

  return (
    <Page title={q ? `“${q}”` : 'Search'} className="search-page">
      <div className="search-page__bar">
        <Tabs items={tabs} value={tab} onChange={setTab} label="Result type" />
        {pending > 1 && (
          <span className="queue-chip" role="status">
            <Spinner label="Waiting" />
            {pending} requests queued
          </span>
        )}
      </div>

      {!q && <SearchHome />}

      {q && tab === 'all' && (
        <>
          <Interpretation state={songs} />
          {nothing && (
            <EmptyState title={`Nothing found for “${q}”`}>
              <p>Check the spelling, try fewer words, or search for the artist instead.</p>
            </EmptyState>
          )}
          {!(songs.status === 'success' && !songs.items.length) && (
            <section aria-labelledby="songs-head">
              <SectionHead title="Songs" id="songs-head">
                {songs.status === 'success' && dedupedSongs.length > 5 && (
                  <button type="button" className="link-btn" onClick={() => setTab('songs')}>
                    All songs
                  </button>
                )}
              </SectionHead>
              <SongResults state={songs} limit={5} showAll={settings.showAllVersions} />
            </section>
          )}
          {!(artists.status === 'success' && !artists.items.length) && (
            <section aria-labelledby="artists-head">
              <SectionHead title="Artists" id="artists-head">
                {artists.status === 'success' && artists.items.length > 6 && (
                  <button type="button" className="link-btn" onClick={() => setTab('artists')}>
                    All artists
                  </button>
                )}
              </SectionHead>
              {artists.status === 'loading' ? (
                <CardSkeletons count={6} round />
              ) : artists.status === 'error' ? (
                <ErrorState message={artists.error ?? ''} onRetry={artists.retry} />
              ) : (
                <CardGrid label="Artists" variant="artists">
                  {artists.items.slice(0, 6).map((a) => (
                    <ArtistCard key={a.mbid} artist={a} />
                  ))}
                </CardGrid>
              )}
            </section>
          )}
          {!(albums.status === 'success' && !albums.items.length) && (
            <section aria-labelledby="albums-head">
              <SectionHead title="Albums" id="albums-head">
                {albums.status === 'success' && albums.items.length > 6 && (
                  <button type="button" className="link-btn" onClick={() => setTab('albums')}>
                    All albums
                  </button>
                )}
              </SectionHead>
              {albums.status === 'loading' ? (
                <CardSkeletons count={6} />
              ) : albums.status === 'error' ? (
                <ErrorState message={albums.error ?? ''} onRetry={albums.retry} />
              ) : (
                <CardGrid label="Albums">
                  {albums.items.slice(0, 6).map((a) => (
                    <AlbumCard key={a.mbid} album={a} />
                  ))}
                </CardGrid>
              )}
            </section>
          )}
          {local.length > 0 && (
            <section aria-labelledby="in-library">
              <SectionHead title="Already in your library" id="in-library">
                <Link className="inline-link" to={`/library?q=${encodeURIComponent(q)}`}>
                  Filter library
                </Link>
              </SectionHead>
              <SongList label="In your library">
                {local.map((item) => (
                  <EntityRow key={item.key} entity={item} />
                ))}
              </SongList>
            </section>
          )}
        </>
      )}

      {q && tab === 'songs' && (
        <section aria-label="Songs">
          <div className="results-bar">
            <Interpretation state={songs} />
            <label className="switch-label">
              <input
                type="checkbox"
                className="switch"
                checked={settings.showAllVersions}
                onChange={(e) => updateSettings({ showAllVersions: e.target.checked })}
              />
              Show every version
            </label>
          </div>
          <SongResults state={songs} showAll={settings.showAllVersions} />
          {songs.status === 'success' && <LoadMore state={songs} />}
        </section>
      )}

      {q && tab === 'albums' && (
        <section aria-label="Albums">
          <Interpretation state={albums} />
          {albums.status === 'loading' ? (
            <CardSkeletons count={12} />
          ) : albums.status === 'error' && !albums.items.length ? (
            <ErrorState message={albums.error ?? ''} onRetry={albums.retry} />
          ) : albums.items.length === 0 ? (
            <p className="muted">No albums found.</p>
          ) : (
            <CardGrid label="Albums">
              {albums.items.map((a) => (
                <AlbumCard key={a.mbid} album={a} />
              ))}
            </CardGrid>
          )}
          {albums.status === 'success' && <LoadMore state={albums} />}
        </section>
      )}

      {q && tab === 'artists' && (
        <section aria-label="Artists">
          {artists.status === 'loading' ? (
            <CardSkeletons count={12} round />
          ) : artists.status === 'error' && !artists.items.length ? (
            <ErrorState message={artists.error ?? ''} onRetry={artists.retry} />
          ) : artists.items.length === 0 ? (
            <p className="muted">No artists found.</p>
          ) : (
            <CardGrid label="Artists" variant="artists">
              {artists.items.map((a) => (
                <ArtistCard key={a.mbid} artist={a} />
              ))}
            </CardGrid>
          )}
          {artists.status === 'success' && <LoadMore state={artists} />}
        </section>
      )}

      <p className="attribution">
        Results from{' '}
        <a
          className="inline-link"
          href="https://musicbrainz.org"
          target="_blank"
          rel="noopener noreferrer"
        >
          MusicBrainz
        </a>
        , cover art from the{' '}
        <a
          className="inline-link"
          href="https://coverartarchive.org"
          target="_blank"
          rel="noopener noreferrer"
        >
          Cover Art Archive
        </a>
        .
      </p>
    </Page>
  )
}
