import { ExternalLink } from 'lucide-react'
import { useMemo } from 'react'
import { Link, useParams } from 'react-router'
import { Cover } from '../components/Cover'
import {
  EntityHeader,
  GenreChips,
  OpenInPanel,
  PersonalPanel,
  WebLinksPanel,
} from '../components/DetailParts'
import { ArtistLinks } from '../components/Items'
import { ItemMenu } from '../components/ItemMenu'
import { OpenButton } from '../components/OpenButton'
import { Page } from '../components/Page'
import { SaveButton } from '../components/SaveButton'
import { EmptyState, ErrorState, Spinner } from '../components/States'
import { useAsync } from '../hooks/useAsync'
import { useItem } from '../hooks/useLibrary'
import { formatDate, formatDuration, yearOf } from '../lib/format'
import { getRecording } from '../lib/musicbrainz/api'
import { mapRecording } from '../lib/musicbrainz/mappers'
import { linksFromRelations } from '../lib/services'
import { entityPath, itemKey, musicBrainzUrl } from '../lib/types'

interface Appearance {
  groupId: string
  releaseId: string
  title: string
  type?: string
  secondary: string[]
  date?: string
}

export function SongPage() {
  const { mbid = '' } = useParams()
  const saved = useItem(itemKey('recording', mbid))
  const {
    data: raw,
    error,
    loading,
    retry,
  } = useAsync(mbid ? `recording:${mbid}` : null, (signal) => getRecording(mbid, { signal }))
  const savedSong = saved?.type === 'recording' ? saved : undefined
  const fresh = useMemo(() => (raw ? mapRecording(raw) : undefined), [raw])
  const song = fresh ?? savedSong
  const web = useMemo(() => linksFromRelations(raw?.relations), [raw])
  const linkable = useMemo(
    () => (song ? { ...song, links: { ...(savedSong?.links ?? {}), ...web.services } } : undefined),
    [song, savedSong?.links, web.services],
  )

  const appearances = useMemo(() => {
    const groups = new Map<string, Appearance>()
    for (const r of raw?.releases ?? []) {
      const g = r['release-group']
      if (!g?.id) continue
      const existing = groups.get(g.id)
      const date = r.date || g['first-release-date']
      if (!existing || (date && (!existing.date || date < existing.date))) {
        groups.set(g.id, {
          groupId: g.id,
          releaseId: r.id,
          title: g.title ?? r.title,
          type: g['primary-type'] ?? undefined,
          secondary: g['secondary-types'] ?? [],
          date: date || undefined,
        })
      }
    }
    return [...groups.values()].sort((a, b) => (a.date ?? '9999').localeCompare(b.date ?? '9999'))
  }, [raw])

  if (!song) {
    if (loading) {
      return (
        <Page title="Song">
          <div className="page-loading">
            <Spinner label="Loading song" />
          </div>
        </Page>
      )
    }
    return (
      <Page title="Song not found">
        <EmptyState title="Couldn’t load this song">
          {error && <ErrorState message={error} onRetry={retry} />}
        </EmptyState>
      </Page>
    )
  }

  const year = yearOf(song.date)

  return (
    <Page title={song.title} className="detail">
      <EntityHeader
        kind="Song"
        title={song.title}
        art={
          <Cover
            eager
            size={500}
            source={{
              type: 'recording',
              mbid: song.mbid,
              albumMbid: song.albumMbid,
              releaseMbid: song.releaseMbid,
            }}
            title={song.album ?? song.title}
          />
        }
        subtitle={<ArtistLinks artists={song.artists} credit={song.artistCredit} />}
        meta={
          <>
            {song.album && song.albumMbid ? (
              <Link className="inline-link" to={entityPath('release-group', song.albumMbid)}>
                {song.album}
              </Link>
            ) : (
              song.album && <span>{song.album}</span>
            )}
            {year && <span className="tabular">{year}</span>}
            {song.lengthMs ? (
              <span className="tabular">{formatDuration(song.lengthMs)}</span>
            ) : null}
            {song.disambiguation && <span>{song.disambiguation}</span>}
          </>
        }
        actions={
          linkable && (
            <>
              <SaveButton entity={song} variant="label" />
              <OpenButton entity={linkable} />
              <ItemMenu entity={linkable} />
            </>
          )
        }
      />
      {error && raw === undefined && savedSong && (
        <p className="offline-note">Showing your saved copy. {error}</p>
      )}

      <div className="detail__grid">
        <div className="detail__main">
          {linkable && <OpenInPanel entity={linkable} />}

          {appearances.length > 0 && (
            <section className="panel" aria-labelledby="appears-title">
              <h2 className="panel__title" id="appears-title">
                Appears on
              </h2>
              <ul className="mini-grid">
                {appearances.slice(0, 12).map((a) => (
                  <li key={a.groupId} className="mini-card">
                    <Cover
                      source={{ type: 'release-group', mbid: a.groupId, releaseMbid: a.releaseId }}
                      title={a.title}
                    />
                    <Link
                      className="mini-card__title stretched"
                      to={entityPath('release-group', a.groupId)}
                    >
                      {a.title}
                    </Link>
                    <span className="mini-card__meta">
                      {[yearOf(a.date), a.secondary[0] ?? a.type].filter(Boolean).join(', ')}
                    </span>
                  </li>
                ))}
              </ul>
              {appearances.length > 12 && (
                <p className="muted small">
                  And {appearances.length - 12} more releases on MusicBrainz.
                </p>
              )}
            </section>
          )}

          <section className="panel" aria-labelledby="details-title">
            <h2 className="panel__title" id="details-title">
              Details
            </h2>
            <dl className="facts">
              {song.date && (
                <div>
                  <dt>First released</dt>
                  <dd>{formatDate(song.date)}</dd>
                </div>
              )}
              {song.lengthMs ? (
                <div>
                  <dt>Length</dt>
                  <dd className="tabular">{formatDuration(song.lengthMs)}</dd>
                </div>
              ) : null}
              {song.isrcs?.length ? (
                <div>
                  <dt>ISRC</dt>
                  <dd className="tabular">{song.isrcs.join(', ')}</dd>
                </div>
              ) : null}
              <div>
                <dt>MusicBrainz</dt>
                <dd>
                  <a
                    className="inline-link"
                    href={musicBrainzUrl('recording', song.mbid)}
                    target="_blank"
                    rel="noopener noreferrer"
                  >
                    View or edit this recording <ExternalLink size={12} aria-hidden />
                  </a>
                </dd>
              </div>
            </dl>
            <GenreChips genres={song.genres} />
          </section>
          <WebLinksPanel links={web.web} />
        </div>
        <aside className="detail__side">
          {savedSong ? (
            <PersonalPanel item={savedSong} />
          ) : (
            <section className="panel panel--cta">
              <h2 className="panel__title">Make it yours</h2>
              <p>Save this song to rate it, tag it, write notes and file it in your sets.</p>
              <SaveButton entity={song} variant="label" />
            </section>
          )}
        </aside>
      </div>
    </Page>
  )
}
