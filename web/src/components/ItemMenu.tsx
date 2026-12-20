import { Copy, Disc3, Ellipsis, ExternalLink, Info, ListPlus, MicVocal, Trash2 } from 'lucide-react'
import { useNavigate } from 'react-router'
import { useActions } from '../context/actions'
import { resolveLinks } from '../lib/services'
import { getSettings } from '../lib/settings'
import {
  entityPath,
  itemKey,
  musicBrainzUrl,
  type CollectionItem,
  type MusicEntity,
} from '../lib/types'
import { Menu, type MenuSection } from './Menu'
import { linkMenuItems } from './menuItems'

type Target = (MusicEntity | CollectionItem) & { links?: Record<string, string> }

interface Props {
  entity: Target
  /** Extra items for the context, e.g. "Remove from this list". */
  extra?: MenuSection
}

/** The "more" menu shown on every song, album and artist. */
export function ItemMenu({ entity, extra }: Props) {
  const navigate = useNavigate()
  const { isSaved, remove, openListPicker, copy } = useActions()

  const sections = (): MenuSection[] => {
    const settings = getSettings()
    const players = resolveLinks(entity, settings, 'player')
    const info = resolveLinks(entity, settings, 'info')
    const saved = isSaved(entity)
    const name =
      entity.type === 'artist' ? entity.title : `${entity.artistCredit} - ${entity.title}`
    const primaryArtist = entity.type !== 'artist' ? entity.artists[0] : undefined

    const go: MenuSection = {
      items: [
        {
          id: 'details',
          label: 'Details',
          icon: <Info size={16} />,
          onSelect: () => navigate(entityPath(entity.type, entity.mbid)),
        },
        ...(primaryArtist
          ? [
              {
                id: 'artist',
                label: `Go to ${primaryArtist.name}`,
                icon: <MicVocal size={16} />,
                onSelect: () => navigate(entityPath('artist', primaryArtist.id)),
              },
            ]
          : []),
        ...(entity.type === 'recording' && entity.albumMbid
          ? [
              {
                id: 'album',
                label: 'Go to album',
                icon: <Disc3 size={16} />,
                onSelect: () => navigate(entityPath('release-group', entity.albumMbid as string)),
              },
            ]
          : []),
      ],
    }

    const open: MenuSection = {
      items: [
        {
          id: 'open-in',
          label: 'Open in…',
          icon: <ExternalLink size={16} />,
          submenuTitle: 'Open in',
          submenu: [
            ...linkMenuItems(players),
            ...linkMenuItems(info),
            {
              id: 'musicbrainz',
              label: 'MusicBrainz',
              href: musicBrainzUrl(entity.type, entity.mbid),
              icon: <ExternalLink size={16} />,
            },
          ],
        },
        {
          id: 'sets',
          label: 'Add to set…',
          icon: <ListPlus size={16} />,
          onSelect: () => openListPicker([entity]),
        },
        {
          id: 'copy',
          label: entity.type === 'artist' ? 'Copy name' : 'Copy artist and title',
          icon: <Copy size={16} />,
          onSelect: () => void copy(name, `Copied “${name}”`),
        },
      ],
    }

    const out: MenuSection[] = [open, go]
    if (extra) out.push(extra)
    if (saved) {
      const keys =
        entity.type === 'recording' && 'versionIds' in entity && entity.versionIds?.length
          ? entity.versionIds.map((id) => itemKey('recording', id))
          : [itemKey(entity.type, entity.mbid)]
      out.push({
        items: [
          {
            id: 'remove',
            label: 'Remove from library',
            icon: <Trash2 size={16} />,
            danger: true,
            onSelect: () => void remove(keys, `“${entity.title}”`),
          },
        ],
      })
    }
    return out
  }

  return (
    <Menu
      label={`Actions for “${entity.title}”`}
      sections={sections}
      renderTrigger={(props) => (
        <button
          type="button"
          className="btn btn--icon btn--ghost item-menu-trigger"
          aria-label={`More actions for “${entity.title}”`}
          {...props}
          onClick={(e) => {
            e.preventDefault()
            e.stopPropagation()
            props.onClick()
          }}
        >
          <Ellipsis size={20} aria-hidden />
        </button>
      )}
    />
  )
}
