import type { ReactNode } from 'react'
import { Link } from 'react-router'
import { yearOf } from '../lib/format'
import { TYPE_LABEL, entityPath, type CollectionItem, type MusicEntity } from '../lib/types'
import { Cover } from './Cover'
import { artistMeta } from '../lib/entity'
import { ArtistLinks, SongRow, type Selection } from './Items'
import { ItemMenu } from './ItemMenu'
import type { MenuSection } from './Menu'
import { OpenButton } from './OpenButton'
import { SaveButton } from './SaveButton'

interface Props {
  entity: MusicEntity | CollectionItem
  menuExtra?: MenuSection
  selection?: Selection
  leading?: ReactNode
  showType?: boolean
  anchorId?: string
}

/** One row for any entity type; songs use the song layout. */
export function EntityRow({
  entity,
  menuExtra,
  selection,
  leading,
  showType = true,
  anchorId,
}: Props) {
  if (entity.type === 'recording') {
    return (
      <SongRow
        song={entity}
        menuExtra={menuExtra}
        selection={selection}
        leading={leading}
        anchorId={anchorId}
      />
    )
  }
  const isArtist = entity.type === 'artist'
  const year = isArtist ? yearOf(entity.lifeSpan?.begin) : yearOf(entity.date)
  return (
    <li id={anchorId} className={`song-row entity-row${selection?.selected ? ' is-selected' : ''}`}>
      {leading}
      {selection && (
        <button
          type="button"
          role="checkbox"
          aria-checked={selection.selected}
          aria-label={`Select “${entity.title}”`}
          className={`select-box${selection.selected ? ' is-checked' : ''}`}
          onClick={(e) => {
            e.preventDefault()
            selection.onToggle({ shiftKey: e.shiftKey })
          }}
        />
      )}
      <Cover
        className="song-row__cover"
        shape={isArtist ? 'round' : 'square'}
        source={
          isArtist
            ? { type: 'artist', mbid: entity.mbid, imageUrl: entity.imageUrl }
            : { type: 'release-group', mbid: entity.mbid, releaseMbid: entity.releaseMbid }
        }
        title={entity.title}
      />
      <div className="song-row__main">
        <Link className="song-row__title stretched" to={entityPath(entity.type, entity.mbid)}>
          {entity.title}
        </Link>
        <span className="song-row__artist">
          {isArtist ? (
            artistMeta(entity).join(', ') || entity.disambiguation
          ) : (
            <ArtistLinks artists={entity.artists} credit={entity.artistCredit} />
          )}
        </span>
      </div>
      <span className="song-row__album">
        {showType && (
          <span className="type-pill" data-type={entity.type}>
            {isArtist
              ? TYPE_LABEL.artist.one
              : (entity.primaryType ?? TYPE_LABEL['release-group'].one)}
          </span>
        )}
      </span>
      <span className="song-row__year tabular">{year ?? ''}</span>
      <span className="song-row__len" />
      <span className="song-row__actions">
        <SaveButton entity={entity} />
        <OpenButton entity={entity} compact />
        <ItemMenu entity={entity} extra={menuExtra} />
      </span>
    </li>
  )
}
