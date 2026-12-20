import { ExternalLink } from 'lucide-react'
import { useMemo } from 'react'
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
import { ArtistLinks, SongList, SongRow } from '../components/Items'
import { ItemMenu } from '../components/ItemMenu'
import { OpenButton } from '../components/OpenButton'
import { Page } from '../components/Page'
import { SaveButton } from '../components/SaveButton'
import { EmptyState, ErrorState, RowSkeletons, Spinner } from '../components/States'
import { useAsync } from '../hooks/useAsync'
import { useItem } from '../hooks/useLibrary'
import { formatDate, formatTotalDuration, plural, yearOf } from '../lib/format'
import { getRelease, getReleaseGroup, preferredReleaseId } from '../lib/musicbrainz/api'
import { creditArtists, creditString, mapReleaseGroup, topGenres } from '../lib/musicbrainz/mappers'
import { linksFromRelations } from '../lib/services'
import { useSettings } from '../lib/settings'
import { itemKey, musicBrainzUrl, type SongEntity } from '../lib/types'
import { getWikiSummary } from '../lib/wiki'

export function AlbumPage() {
  const { mbid = '' } = useParams()
  const { wikiLang } = useSettings()
  const saved = useItem(itemKey('release-group', mbid))
  const savedAlbum = saved?.type === 'release-group' ? saved : undefined

  const group = useAsync(mbid ? `release-group:${mbid}` : null, (signal) =>
    getReleaseGroup(mbid, { signal }),
  )
  const releaseId = group.data ? preferredReleaseId(group.data) : undefined
  const release = useAsync(releaseId ? `release:${releaseId}` : null, (signal) =>
    getRelease(releaseId as string, { signal }),
  )
  const wiki = useAsync(group.data ? `wiki:rg:${mbid}:${wikiLang}` : null, (signal) =>
    getWikiSummary(group.data?.relations, wikiLang, { signal, priority: -1 }),
  )

  const album = useMemo(() => {
    if (!group.data) return savedAlbum
    const fresh = mapReleaseGroup(group.data)
    return { ...fresh, releaseMbid: releaseId ?? fresh.releaseMbid }
  }, [group.data, releaseId, savedAlbum])

  const links = useMemo(() => {
    const a = linksFromRelations(group.data?.relations)
    const b = linksFromRelations(release.data?.relations)
    return {
      services: { ...b.services, ...a.services },
      web: [...a.web, ...b.web.filter((w) => !a.web.some((x) => x.url === w.url))],
    }
  }, [group.data, release.data])

  const linkable = useMemo(
    () =>
      album ? { ...album, links: { ...(savedAlbum?.links ?? {}), ...links.services } } : undefined,
    [album, savedAlbum?.links, links.services],
  )

  const media = useMemo(() => {
    const r = release.data
    if (!r || !album) return []
    return (r.media ?? []).map((medium) => ({
      position: medium.position,
      format: medium.format,
      title: medium.title,
      tracks: (medium.tracks ?? []).map((track) => {
        const credit =
          track['artist-credit'] ?? track.recording['artist-credit'] ?? r['artist-credit']
        const song: SongEntity = {
          type: 'recording',
          mbid: track.recording.id,
          title: track.title || track.recording.title,
          artistCredit: creditString(credit),
          artists: creditArtists(credit),
          album: album.title,
          albumMbid: album.mbid,
          releaseMbid: r.id,
          albumType: album.primaryType,
          date: track.recording['first-release-date'] || r.date || undefined,
          lengthMs: track.length ?? track.recording.length ?? undefined,
          genres: topGenres(track.recording),
        }
        return { number: track.number || String(track.position), song }
      }),
    }))
  }, [release.data, album])

  if (!album) {
    if (group.loading) {
      return (
        <Page title="Album">
          <div className="page-loading">
            <Spinner label="Loading album" />
          </div>
        </Page>
      )
    }
    return (
      <Page title="Album not found">
        <EmptyState title="Couldn’t load this album">
          {group.error && <ErrorState message={group.error} onRetry={group.retry} />}
        </EmptyState>
      </Page>
    )
  }

  const totalMs = media.flatMap((m) => m.tracks).reduce((sum, t) => sum + (t.song.lengthMs ?? 0), 0)
  const trackCount = media.reduce((n, m) => n + m.tracks.length, 0)
  const label = release.data?.['label-info']?.find((l) => l.label?.name)
  const kind = album.secondaryTypes.length
    ? `${album.primaryType ?? 'Album'}, ${album.secondaryTypes.join(', ')}`
    : (album.primaryType ?? 'Album')

  return (
    <Page title={album.title} className="detail">
      <EntityHeader
        kind={kind}
        title={album.title}
        art={
          <Cover
            eager
            size={500}
            source={{ type: 'release-group', mbid: album.mbid, releaseMbid: album.releaseMbid }}
            title={album.title}
          />
        }
        subtitle={<ArtistLinks artists={album.artists} credit={album.artistCredit} />}
        meta={
          <>
            {yearOf(album.date) && <span className="tabular">{yearOf(album.date)}</span>}
            {trackCount > 0 && <span>{plural(trackCount, 'track')}</span>}
            {totalMs > 0 && <span>{formatTotalDuration(totalMs)}</span>}
            {label?.label && <span>{label.label.name}</span>}
          </>
        }
        actions={
          linkable && (
            <>
              <SaveButton entity={album} variant="label" />
              <OpenButton entity={linkable} />
              <ItemMenu entity={linkable} />
            </>
          )
        }
      />
      {group.error && savedAlbum && (
        <p className="offline-note">Showing your saved copy. {group.error}</p>
      )}

      <div className="detail__grid">
        <div className="detail__main">
          <section className="panel" aria-labelledby="tracks-title">
            <h2 className="panel__title" id="tracks-title">
              Tracks
            </h2>
            {release.loading || (group.loading && !media.length) ? (
              <RowSkeletons count={8} />
            ) : release.error ? (
              <ErrorState message={release.error} onRetry={release.retry} />
            ) : media.length === 0 ? (
              <p className="muted">MusicBrainz has no track list for this album yet.</p>
            ) : (
              media.map((m) => (
                <div key={m.position} className="medium">
                  {media.length > 1 && (
                    <h3 className="medium__title">
                      Disc {m.position}
                      {m.title ? `: ${m.title}` : ''}
                      {m.format ? <span className="muted"> ({m.format})</span> : null}
                    </h3>
                  )}
                  <SongList label={`Disc ${m.position}`}>
                    {m.tracks.map((t) => (
                      <SongRow
                        key={`${m.position}-${t.number}-${t.song.mbid}`}
                        song={t.song}
                        number={t.number}
                        showAlbum={false}
                        meta={null}
                      />
                    ))}
                  </SongList>
                </div>
              ))
            )}
          </section>
          {wiki.data && <WikiPanel wiki={wiki.data} />}
          {linkable && <OpenInPanel entity={linkable} />}
          <section className="panel" aria-labelledby="album-details">
            <h2 className="panel__title" id="album-details">
              Details
            </h2>
            <dl className="facts">
              {album.date && (
                <div>
                  <dt>First released</dt>
                  <dd>{formatDate(album.date)}</dd>
                </div>
              )}
              {label?.label && (
                <div>
                  <dt>Label</dt>
                  <dd>
                    {label.label.name}
                    {label['catalog-number'] ? (
                      <span className="muted"> ({label['catalog-number']})</span>
                    ) : null}
                  </dd>
                </div>
              )}
              {album.releaseCount ? (
                <div>
                  <dt>Editions</dt>
                  <dd>{plural(album.releaseCount, 'release')} on MusicBrainz</dd>
                </div>
              ) : null}
              <div>
                <dt>MusicBrainz</dt>
                <dd>
                  <a
                    className="inline-link"
                    href={musicBrainzUrl('release-group', album.mbid)}
                    target="_blank"
                    rel="noopener noreferrer"
                  >
                    View or edit this album <ExternalLink size={12} aria-hidden />
                  </a>
                </dd>
              </div>
            </dl>
            <GenreChips genres={album.genres} />
          </section>
          <WebLinksPanel links={links.web} />
        </div>
        <aside className="detail__side">
          {savedAlbum ? (
            <PersonalPanel item={savedAlbum} />
          ) : (
            <section className="panel panel--cta">
              <h2 className="panel__title">Make it yours</h2>
              <p>Save this album to rate it, tag it, write notes and file it in your sets.</p>
              <SaveButton entity={album} variant="label" />
            </section>
          )}
        </aside>
      </div>
    </Page>
  )
}
