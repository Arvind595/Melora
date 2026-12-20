import { ExternalLink } from 'lucide-react'
import { useEffect, useMemo, useState } from 'react'
import { useParams } from 'react-router'
import { Cover } from '../components/Cover'
import {
  EntityHeader,
  GenreChips,
  OpenInPanel,
  PersonalPanel,
  WebLinksPanel,
  WikiPanel,
} from '../components/DetailParts'
import { AlbumCard, CardGrid, SongList, SongRow } from '../components/Items'
import { ItemMenu } from '../components/ItemMenu'
import { OpenButton } from '../components/OpenButton'
import { Page } from '../components/Page'
import { SaveButton } from '../components/SaveButton'
import {
  CardSkeletons,
  EmptyState,
  ErrorState,
  RowSkeletons,
  SectionHead,
  Spinner,
} from '../components/States'
import { useAsync } from '../hooks/useAsync'
import { useItem } from '../hooks/useLibrary'
import { countryName, formatCompact, yearOf } from '../lib/format'
import { errorMessage, isAbortError } from '../lib/http'
import { getTopSongs } from '../lib/listenbrainz'
import { browseArtistReleaseGroups, getArtist } from '../lib/musicbrainz/api'
import {
  DISCOGRAPHY_SECTIONS,
  discographySection,
  mapArtist,
  type DiscographySection,
} from '../lib/musicbrainz/mappers'
import { linksFromRelations } from '../lib/services'
import { useSettings } from '../lib/settings'
import { itemKey, musicBrainzUrl, type AlbumEntity } from '../lib/types'
import { getWikiSummary } from '../lib/wiki'

/** Loads an artist's release groups page by page (100 per request). */
function useDiscography(mbid: string) {
  const [pages, setPages] = useState<{
    key: string
    mbid: string
    items: AlbumEntity[]
    total: number
    next?: number
    error?: string
  }>({
    key: '',
    mbid: '',
    items: [],
    total: 0,
  })
  const [offset, setOffset] = useState<{ mbid: string; value: number }>({ mbid, value: 0 })
  const [attempt, setAttempt] = useState(0)
  const requested = offset.mbid === mbid ? offset.value : 0
  const key = `${mbid}:${requested}:${attempt}`

  useEffect(() => {
    if (!mbid) return
    const controller = new AbortController()
    browseArtistReleaseGroups(mbid, requested, { signal: controller.signal })
      .then((page) => {
        if (controller.signal.aborted) return
        setPages((prev) => ({
          key,
          mbid,
          items:
            requested === 0 || prev.mbid !== mbid ? page.items : [...prev.items, ...page.items],
          total: page.total,
          next: page.nextOffset,
        }))
      })
      .catch((err: unknown) => {
        if (controller.signal.aborted || isAbortError(err)) return
        const error = errorMessage(err)
        setPages((prev) =>
          prev.mbid === mbid ? { ...prev, key, error } : { key, mbid, items: [], total: 0, error },
        )
      })
    return () => controller.abort()
  }, [mbid, requested, attempt, key])

  const current = pages.mbid === mbid
  return {
    items: current ? pages.items : [],
    total: current ? pages.total : 0,
    next: current ? pages.next : undefined,
    loading: !!mbid && pages.key !== key,
    error: pages.key === key ? pages.error : undefined,
    loadMore: () => current && pages.next !== undefined && setOffset({ mbid, value: pages.next }),
    retry: () => setAttempt((n) => n + 1),
  }
}

function DiscographySectionView({
  title,
  albums,
}: {
  title: DiscographySection
  albums: AlbumEntity[]
}) {
  const [expanded, setExpanded] = useState(false)
  const limit = 12
  const shown = expanded ? albums : albums.slice(0, limit)
  return (
    <section aria-label={title} className="disco-section">
      <SectionHead title={`${title}`}>
        <span className="muted small">{albums.length}</span>
      </SectionHead>
      <CardGrid label={title}>
        {shown.map((album) => (
          <AlbumCard key={album.mbid} album={album} />
        ))}
      </CardGrid>
      {albums.length > limit && (
        <div className="load-more">
          <button type="button" className="btn" onClick={() => setExpanded((e) => !e)}>
            {expanded ? 'Show fewer' : `Show all ${albums.length}`}
          </button>
        </div>
      )}
    </section>
  )
}

export function ArtistPage() {
  const { mbid = '' } = useParams()
  const { wikiLang } = useSettings()
  const saved = useItem(itemKey('artist', mbid))
  const savedArtist = saved?.type === 'artist' ? saved : undefined

  const artistReq = useAsync(mbid ? `artist:${mbid}` : null, (signal) =>
    getArtist(mbid, { signal }),
  )
  const raw = artistReq.data
  const wiki = useAsync(raw ? `wiki:artist:${mbid}:${wikiLang}` : null, (signal) =>
    getWikiSummary(raw?.relations, wikiLang, { signal }),
  )
  const top = useAsync(raw ? `top:${mbid}` : null, (signal) =>
    getTopSongs(mbid, raw?.name ?? '', { signal }),
  )
  const disco = useDiscography(mbid)

  const imageUrl = wiki.data?.thumbnail ?? savedArtist?.imageUrl
  const artist = useMemo(
    () => (raw ? { ...mapArtist(raw), imageUrl } : savedArtist),
    [raw, imageUrl, savedArtist],
  )
  const links = useMemo(() => linksFromRelations(raw?.relations), [raw])
  const linkable = useMemo(
    () =>
      artist
        ? { ...artist, links: { ...(savedArtist?.links ?? {}), ...links.services } }
        : undefined,
    [artist, savedArtist?.links, links.services],
  )

  const sections = useMemo(() => {
    const map = new Map<DiscographySection, AlbumEntity[]>()
    for (const album of disco.items) {
      const s = discographySection(album)
      map.set(s, [...(map.get(s) ?? []), album])
    }
    for (const list of map.values()) list.sort((a, b) => (b.date ?? '').localeCompare(a.date ?? ''))
    return DISCOGRAPHY_SECTIONS.filter((s) => map.has(s)).map((s) => ({
      title: s,
      albums: map.get(s) ?? [],
    }))
  }, [disco.items])

  if (!artist) {
    if (artistReq.loading) {
      return (
        <Page title="Artist">
          <div className="page-loading">
            <Spinner label="Loading artist" />
          </div>
        </Page>
      )
    }
    return (
      <Page title="Artist not found">
        <EmptyState title="Couldn’t load this artist">
          {artistReq.error && <ErrorState message={artistReq.error} onRetry={artistReq.retry} />}
        </EmptyState>
      </Page>
    )
  }

  const begin = yearOf(artist.lifeSpan?.begin)
  const end = yearOf(artist.lifeSpan?.end)
  const span = begin
    ? end
      ? `${begin}–${end}`
      : artist.lifeSpan?.ended
        ? `${begin}`
        : `${begin}–present`
    : undefined
  const place = countryName(artist.country) ?? artist.area

  return (
    <Page title={artist.title} className="detail detail--artist">
      <EntityHeader
        kind={artist.artistType ?? 'Artist'}
        title={artist.title}
        art={
          <Cover
            eager
            shape="round"
            source={{ type: 'artist', mbid: artist.mbid, imageUrl }}
            title={artist.title}
          />
        }
        subtitle={artist.disambiguation}
        meta={
          <>
            {place && <span>{place}</span>}
            {artist.beginArea && artist.beginArea !== place && <span>From {artist.beginArea}</span>}
            {span && <span className="tabular">{span}</span>}
          </>
        }
        actions={
          linkable && (
            <>
              <SaveButton entity={artist} variant="label" />
              <OpenButton entity={linkable} />
              <ItemMenu entity={linkable} />
            </>
          )
        }
      />
      {artistReq.error && savedArtist && (
        <p className="offline-note">Showing your saved copy. {artistReq.error}</p>
      )}
      <GenreChips genres={artist.genres} />

      <div className="detail__grid">
        <div className="detail__main">
          <section className="panel" aria-labelledby="popular-title">
            <h2 className="panel__title" id="popular-title">
              Popular songs
            </h2>
            {top.loading ? (
              <RowSkeletons count={5} />
            ) : top.error ? (
              <p className="muted">Play counts from ListenBrainz are unavailable right now.</p>
            ) : top.data && top.data.length > 0 ? (
              <>
                <SongList label="Popular songs">
                  {top.data.slice(0, 10).map((song, i) => (
                    <SongRow
                      key={song.mbid}
                      song={song}
                      number={String(i + 1)}
                      meta={
                        <span
                          title={`${song.listenCount.toLocaleString()} listens on ListenBrainz`}
                        >
                          {formatCompact(song.listenCount)}
                        </span>
                      }
                    />
                  ))}
                </SongList>
                <p className="muted small">
                  Ranked by listens on ListenBrainz; the number is total plays.
                </p>
              </>
            ) : (
              <p className="muted">No play counts on ListenBrainz yet.</p>
            )}
          </section>

          {wiki.data && <WikiPanel wiki={wiki.data} />}

          <section aria-labelledby="disco-title" className="disco">
            <h2 className="panel__title disco__title" id="disco-title">
              Discography
            </h2>
            {disco.loading && !disco.items.length ? (
              <CardSkeletons count={6} />
            ) : sections.length === 0 ? (
              !disco.error && <p className="muted">No releases on MusicBrainz yet.</p>
            ) : (
              sections.map((s) => (
                <DiscographySectionView key={s.title} title={s.title} albums={s.albums} />
              ))
            )}
            {disco.error ? (
              <ErrorState message={disco.error} onRetry={disco.retry} />
            ) : (
              disco.next !== undefined && (
                <div className="load-more">
                  <button
                    type="button"
                    className="btn"
                    onClick={disco.loadMore}
                    disabled={disco.loading}
                  >
                    {disco.loading
                      ? 'Loading'
                      : `Load more releases (${disco.items.length} of ${disco.total})`}
                  </button>
                </div>
              )
            )}
          </section>
        </div>
        <aside className="detail__side">
          {savedArtist ? (
            <PersonalPanel item={savedArtist} />
          ) : (
            <section className="panel panel--cta">
              <h2 className="panel__title">Make it yours</h2>
              <p>Save this artist to rate, tag, keep notes and file them in your sets.</p>
              <SaveButton entity={artist} variant="label" />
            </section>
          )}
          {linkable && <OpenInPanel entity={linkable} />}
          <WebLinksPanel links={links.web} />
          <p className="small">
            <a
              className="inline-link"
              href={musicBrainzUrl('artist', artist.mbid)}
              target="_blank"
              rel="noopener noreferrer"
            >
              View or edit on MusicBrainz <ExternalLink size={12} aria-hidden />
            </a>
          </p>
        </aside>
      </div>
    </Page>
  )
}
