import { Check } from 'lucide-react'
import { Fragment, type ReactNode } from 'react'
import { Link } from 'react-router'
import { artistMeta } from '../lib/entity'
import { formatDuration, yearOf } from '../lib/format'
import {
  entityPath,
  type AlbumEntity,
  type ArtistEntity,
  type ArtistRef,
  type CollectionItem,
  type MusicEntity,
  type SongEntity,
} from '../lib/types'
import { Cover } from './Cover'
import { ItemMenu } from './ItemMenu'
import type { MenuSection } from './Menu'
import { OpenButton } from './OpenButton'
import { SaveButton } from './SaveButton'

type Song = SongEntity | Extract<CollectionItem, { type: 'recording' }>
type Album = AlbumEntity | Extract<CollectionItem, { type: 'release-group' }>
type Artist = ArtistEntity | Extract<CollectionItem, { type: 'artist' }>

export interface Selection {
  selected: boolean
  onToggle: (event: { shiftKey: boolean }) => void
}

/** Artist names, each linking to its page, joined like the original credit. */
export function ArtistLinks({ artists, credit }: { artists: ArtistRef[]; credit: string }) {
  if (!artists.length) return <span>{credit}</span>
  if (artists.length === 1 && credit && credit !== artists[0].name) {
    return (
      <Link className="inline-link" to={entityPath('artist', artists[0].id)}>
        {credit}
      </Link>
    )
  }
  return (
    <>
      {artists.map((a, i) => (
        <Fragment key={a.id}>
          {i > 0 && (i === artists.length - 1 ? ' & ' : ', ')}
          <Link className="inline-link" to={entityPath('artist', a.id)}>
            {a.name}
          </Link>
        </Fragment>
      ))}
    </>
  )
}

function SelectBox({ selection, label }: { selection: Selection; label: string }) {
  return (
    <button
      type="button"
      role="checkbox"
      aria-checked={selection.selected}
      aria-label={`Select “${label}”`}
      className={`select-box${selection.selected ? ' is-checked' : ''}`}
      onClick={(e) => {
        e.preventDefault()
        e.stopPropagation()
        selection.onToggle({ shiftKey: e.shiftKey })
      }}
    >
      {selection.selected && <Check size={14} strokeWidth={3} aria-hidden />}
    </button>
  )
}

interface SongRowProps {
  song: Song
  /** Track number ("1", "A2") shown instead of the cover. */
  number?: string
  showCover?: boolean
  showAlbum?: boolean
  meta?: ReactNode
  menuExtra?: MenuSection
  selection?: Selection
  leading?: ReactNode
  anchorId?: string
}

export function SongRow({
  song,
  number,
  showCover = true,
  showAlbum = true,
  meta,
  menuExtra,
  selection,
  leading,
  anchorId,
}: SongRowProps) {
  const year = yearOf(song.date)
  const versions = 'versions' in song && song.versions && song.versions > 1 ? song.versions : 0
  return (
    <li
      id={anchorId}
      className={`song-row${selection?.selected ? ' is-selected' : ''}${showAlbum ? '' : ' song-row--no-album'}`}
    >
      {leading}
      {selection && <SelectBox selection={selection} label={song.title} />}
      {number !== undefined ? (
        <span className="song-row__num tabular">{number}</span>
      ) : (
        showCover && (
          <Cover
            className="song-row__cover"
            source={{
              type: 'recording',
              mbid: song.mbid,
              albumMbid: song.albumMbid,
              releaseMbid: song.releaseMbid,
            }}
            title={song.album ?? song.title}
            size={250}
          />
        )
      )}
      <div className="song-row__main">
        <Link className="song-row__title stretched" to={entityPath('recording', song.mbid)}>
          {song.title}
          {song.disambiguation && <span className="song-row__dis"> ({song.disambiguation})</span>}
        </Link>
        <span className="song-row__artist">
          <ArtistLinks artists={song.artists} credit={song.artistCredit} />
          {versions > 0 && <span className="song-row__versions">{versions} versions</span>}
        </span>
      </div>
      {showAlbum && (
        <span className="song-row__album">
          {song.albumMbid ? (
            <Link className="inline-link" to={entityPath('release-group', song.albumMbid)}>
              {song.album}
            </Link>
          ) : (
            song.album
          )}
        </span>
      )}
      <span className="song-row__year tabular">{meta !== undefined ? meta : (year ?? '')}</span>
      <span className="song-row__len tabular">{formatDuration(song.lengthMs)}</span>
      <span className="song-row__actions">
        <SaveButton entity={song} />
        <OpenButton entity={song} compact />
        <ItemMenu entity={song} extra={menuExtra} />
      </span>
    </li>
  )
}

export function SongList({ children, label }: { children: ReactNode; label?: string }) {
  return (
    <ul className="song-list" aria-label={label}>
      {children}
    </ul>
  )
}

interface CardProps {
  menuExtra?: MenuSection
  selection?: Selection
  /** Element id, used by the A–Z rail to scroll to the first item of a letter. */
  anchorId?: string
}

export function AlbumCard({ anchorId, album, menuExtra, selection }: CardProps & { album: Album }) {
  const year = yearOf(album.date)
  const kind = album.secondaryTypes[0] ?? album.primaryType
  return (
    <li id={anchorId} className={`card${selection?.selected ? ' is-selected' : ''}`}>
      <div className="card__art">
        <Cover
          source={{ type: 'release-group', mbid: album.mbid, releaseMbid: album.releaseMbid }}
          title={album.title}
          size={250}
        />
        <span className="card__save">
          <SaveButton entity={album} variant="overlay" />
        </span>
        {selection && <SelectBox selection={selection} label={album.title} />}
      </div>
      <div className="card__text">
        <Link className="card__title stretched" to={entityPath('release-group', album.mbid)}>
          {album.title}
        </Link>
        <span className="card__sub">
          <ArtistLinks artists={album.artists} credit={album.artistCredit} />
        </span>
        <span className="card__meta">
          {year && <span className="tabular">{year}</span>}
          {kind && <span>{kind}</span>}
        </span>
      </div>
      <span className="card__menu">
        <ItemMenu entity={album} extra={menuExtra} />
      </span>
    </li>
  )
}

export function SongCard({ anchorId, song, menuExtra, selection }: CardProps & { song: Song }) {
  const year = yearOf(song.date)
  return (
    <li id={anchorId} className={`card${selection?.selected ? ' is-selected' : ''}`}>
      <div className="card__art">
        <Cover
          source={{
            type: 'recording',
            mbid: song.mbid,
            albumMbid: song.albumMbid,
            releaseMbid: song.releaseMbid,
          }}
          title={song.album ?? song.title}
          size={250}
        />
        <span className="card__save">
          <SaveButton entity={song} variant="overlay" />
        </span>
        {selection && <SelectBox selection={selection} label={song.title} />}
      </div>
      <div className="card__text">
        <Link className="card__title stretched" to={entityPath('recording', song.mbid)}>
          {song.title}
        </Link>
        <span className="card__sub">
          <ArtistLinks artists={song.artists} credit={song.artistCredit} />
        </span>
        <span className="card__meta">
          {year && <span className="tabular">{year}</span>}
          {song.lengthMs ? <span className="tabular">{formatDuration(song.lengthMs)}</span> : null}
        </span>
      </div>
      <span className="card__menu">
        <ItemMenu entity={song} extra={menuExtra} />
      </span>
    </li>
  )
}

export function ArtistCard({
  anchorId,
  artist,
  menuExtra,
  selection,
}: CardProps & { artist: Artist }) {
  const meta = artistMeta(artist)
  return (
    <li id={anchorId} className={`card card--artist${selection?.selected ? ' is-selected' : ''}`}>
      <div className="card__art">
        <Cover
          shape="round"
          source={{ type: 'artist', mbid: artist.mbid, imageUrl: artist.imageUrl }}
          title={artist.title}
        />
        <span className="card__save">
          <SaveButton entity={artist} variant="overlay" />
        </span>
        {selection && <SelectBox selection={selection} label={artist.title} />}
      </div>
      <div className="card__text">
        <Link className="card__title stretched" to={entityPath('artist', artist.mbid)}>
          {artist.title}
        </Link>
        {artist.disambiguation && <span className="card__sub">{artist.disambiguation}</span>}
        <span className="card__meta">
          {meta.map((m) => (
            <span key={m}>{m}</span>
          ))}
        </span>
      </div>
      <span className="card__menu">
        <ItemMenu entity={artist} extra={menuExtra} />
      </span>
    </li>
  )
}

export function CardGrid({
  children,
  label,
  variant,
}: {
  children: ReactNode
  label?: string
  variant?: 'artists'
}) {
  return (
    <ul
      className={`card-grid${variant === 'artists' ? ' card-grid--artists' : ''}`}
      aria-label={label}
    >
      {children}
    </ul>
  )
}

/** Renders any entity in the right shape. */
export function EntityCard({
  entity,
  ...rest
}: CardProps & { entity: MusicEntity | CollectionItem }) {
  if (entity.type === 'artist') return <ArtistCard artist={entity} {...rest} />
  if (entity.type === 'release-group') return <AlbumCard album={entity} {...rest} />
  return <SongCard song={entity} {...rest} />
}
