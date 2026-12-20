import { ChevronDown, ExternalLink } from 'lucide-react'
import { useMemo } from 'react'
import { linkProps } from '../lib/dom'
import { resolveLinks } from '../lib/services'
import { useSettings } from '../lib/settings'
import type { CollectionItem, MusicEntity } from '../lib/types'
import { Menu } from './Menu'
import { linkMenuItems } from './menuItems'
import { ServiceBadge } from './ServiceBadge'

type Linkable = (MusicEntity | CollectionItem) & { links?: Record<string, string> }

/**
 * Split button: the main part opens the default service, the arrow lists
 * every enabled service. `compact` shows only the service badge.
 */
export function OpenButton({ entity, compact = false }: { entity: Linkable; compact?: boolean }) {
  const settings = useSettings()
  const links = useMemo(() => resolveLinks(entity, settings, 'player'), [entity, settings])
  const primary = links.find((l) => l.serviceId === settings.defaultService) ?? links[0]
  if (!primary) return null

  return (
    <div className={`open-split${compact ? ' open-split--compact' : ''}`}>
      <a
        className="open-split__main"
        href={primary.url}
        target={linkProps(primary.url).target}
        rel={linkProps(primary.url).rel}
        aria-label={`Open “${entity.title}” in ${primary.name}`}
        title={`Open in ${primary.name}${primary.exact ? '' : ' (search)'}`}
        onClick={(e) => e.stopPropagation()}
      >
        <ServiceBadge color={primary.color} short={primary.short} size={compact ? 22 : 20} />
        {!compact && <span className="open-split__name">{primary.name}</span>}
        {!compact && <ExternalLink size={14} aria-hidden className="open-split__ext" />}
      </a>
      {links.length > 1 && (
        <Menu
          label={`Open “${entity.title}” in`}
          sections={() => [{ title: 'Open in', items: linkMenuItems(links) }]}
          renderTrigger={(props) => (
            <button
              type="button"
              className="open-split__more"
              aria-label={`More ways to open “${entity.title}”`}
              {...props}
              onClick={(e) => {
                e.stopPropagation()
                props.onClick()
              }}
            >
              <ChevronDown size={16} aria-hidden />
            </button>
          )}
        />
      )}
    </div>
  )
}
