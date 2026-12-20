import { ExternalLink, Link2, Plus, Trash2 } from 'lucide-react'
import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import { useActions } from '../context/actions'
import { useItems, useLists } from '../hooks/useLibrary'
import { addTags, removeTag, toggleInList, updateItem } from '../lib/collection'
import { linkProps } from '../lib/dom'
import { relativeTime } from '../lib/format'
import { resolveLinks, type WebLink } from '../lib/services'
import { useSettings } from '../lib/settings'
import type { CollectionItem, CustomLink, MusicEntity } from '../lib/types'
import type { WikiSummary } from '../lib/wiki'
import { ServiceBadge } from './ServiceBadge'
import { groupSets } from '../lib/sets'
import { Stars } from './Stars'
import { TagEditor } from './TagEditor'

/** Header of a song, album or artist page: big art on the left, text on the right. */
export function EntityHeader({
  art,
  kind,
  title,
  subtitle,
  meta,
  actions,
}: {
  art: ReactNode
  kind: string
  title: string
  subtitle?: ReactNode
  meta?: ReactNode
  actions?: ReactNode
}) {
  return (
    <header className="entity-head">
      <div className="entity-head__art">{art}</div>
      <div className="entity-head__text">
        <p className="entity-head__kind">{kind}</p>
        <h1 className={`entity-head__title display${title.length > 38 ? ' is-long' : ''}`}>
          {title}
        </h1>
        {subtitle && <p className="entity-head__sub">{subtitle}</p>}
        {meta && <div className="entity-head__meta">{meta}</div>}
        {actions && <div className="entity-head__actions">{actions}</div>}
      </div>
    </header>
  )
}

type Linkable = (MusicEntity | CollectionItem) & { links?: Record<string, string> }

/** Every enabled service as a button, marking which ones go straight to the item. */
export function OpenInPanel({ entity }: { entity: Linkable }) {
  const settings = useSettings()
  const players = useMemo(() => resolveLinks(entity, settings, 'player'), [entity, settings])
  const info = useMemo(() => resolveLinks(entity, settings, 'info'), [entity, settings])
  const sorted = useMemo(
    () =>
      [...players].sort(
        (a, b) =>
          Number(b.serviceId === settings.defaultService) -
          Number(a.serviceId === settings.defaultService),
      ),
    [players, settings.defaultService],
  )
  if (!players.length && !info.length) return null
  return (
    <section className="panel" aria-labelledby="open-in-title">
      <h2 className="panel__title" id="open-in-title">
        Open in
      </h2>
      <ul className="service-grid">
        {[...sorted, ...info].map((link) => (
          <li key={link.serviceId}>
            <a
              className={`service-btn${link.exact ? ' service-btn--exact' : ''}`}
              {...linkProps(link.url)}
            >
              <ServiceBadge color={link.color} short={link.short} size={28} />
              <span className="service-btn__text">
                <span className="service-btn__name">{link.name}</span>
                <span className="service-btn__hint">{link.exact ? 'Direct link' : 'Search'}</span>
              </span>
              <ExternalLink size={14} aria-hidden className="service-btn__ext" />
            </a>
          </li>
        ))}
      </ul>
    </section>
  )
}

function NotesField({ item }: { item: CollectionItem }) {
  // While typing, the draft is shown; otherwise the stored notes (which may
  // change from another tab or an import).
  const [draft, setDraft] = useState<string | null>(null)
  const [status, setStatus] = useState<'idle' | 'saving' | 'saved'>('idle')
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined)
  const latest = useRef<string | null>(null)

  useEffect(
    () => () => {
      if (timer.current) {
        clearTimeout(timer.current)
        if (latest.current !== null) void updateItem(item.key, { notes: latest.current })
      }
    },
    [item.key],
  )

  return (
    <div className="field">
      <label className="field__label" htmlFor={`notes-${item.key}`}>
        Notes
        <span className="field__status" aria-live="polite">
          {status === 'saving' ? 'Saving…' : status === 'saved' ? 'Saved' : ''}
        </span>
      </label>
      <textarea
        id={`notes-${item.key}`}
        className="textarea"
        rows={4}
        value={draft ?? item.notes}
        placeholder="Why you love it, where you first heard it, the best version…"
        onChange={(e) => {
          const next = e.target.value
          setDraft(next)
          latest.current = next
          setStatus('saving')
          if (timer.current) clearTimeout(timer.current)
          timer.current = setTimeout(async () => {
            timer.current = undefined
            await updateItem(item.key, { notes: next })
            if (latest.current === next) {
              latest.current = null
              setDraft(null)
            }
            setStatus('saved')
            setTimeout(() => setStatus('idle'), 1500)
          }, 600)
        }}
      />
    </div>
  )
}

function CustomLinksField({ item }: { item: CollectionItem }) {
  const [label, setLabel] = useState('')
  const [url, setUrl] = useState('')
  const valid = /^https?:\/\/\S+\.\S+/i.test(url.trim())

  const save = (links: CustomLink[]) => void updateItem(item.key, { customLinks: links })

  return (
    <div className="field">
      <span className="field__label">Your links</span>
      {item.customLinks.length > 0 && (
        <ul className="custom-links">
          {item.customLinks.map((link, i) => (
            <li key={`${link.url}-${i}`}>
              <a className="inline-link" {...linkProps(link.url)}>
                <Link2 size={14} aria-hidden />
                {link.label || link.url.replace(/^https?:\/\/(www\.)?/, '').slice(0, 48)}
              </a>
              <button
                type="button"
                className="btn btn--icon btn--ghost btn--sm"
                aria-label={`Remove link ${link.label || link.url}`}
                onClick={() => save(item.customLinks.filter((_, j) => j !== i))}
              >
                <Trash2 size={14} aria-hidden />
              </button>
            </li>
          ))}
        </ul>
      )}
      <form
        className="custom-links__form"
        onSubmit={(e) => {
          e.preventDefault()
          if (!valid) return
          save([...item.customLinks, { label: label.trim(), url: url.trim() }])
          setLabel('')
          setUrl('')
        }}
      >
        <input
          className="input"
          aria-label="Link label"
          placeholder="Label, e.g. Live at Glastonbury"
          value={label}
          maxLength={60}
          onChange={(e) => setLabel(e.target.value)}
        />
        <input
          className="input"
          aria-label="Link URL"
          placeholder="https://…"
          inputMode="url"
          value={url}
          onChange={(e) => setUrl(e.target.value)}
        />
        <button type="submit" className="btn" disabled={!valid}>
          <Plus size={16} aria-hidden />
          Add link
        </button>
      </form>
    </div>
  )
}

/** Toggle chips for every set: the quickest way to file an item under a mood. */
function SetsField({ item }: { item: CollectionItem }) {
  const { lists } = useLists()
  const { openListPicker } = useActions()
  const grouped = useMemo(() => groupSets(lists), [lists])
  return (
    <div className="field">
      <span className="field__label">Sets</span>
      {lists.length === 0 ? (
        <div>
          <button type="button" className="btn btn--sm" onClick={() => openListPicker([item])}>
            <Plus size={14} aria-hidden />
            Add to a set
          </button>
        </div>
      ) : (
        <div className="set-chips">
          {grouped.map(({ group, sets }) => (
            <div
              key={group || 'ungrouped'}
              className="set-chips__group"
              role="group"
              aria-label={group || 'Sets'}
            >
              {grouped.length > 1 && <span className="set-chips__label">{group || 'Other'}</span>}
              {sets.map((list) => {
                const on = list.itemKeys.includes(item.key)
                return (
                  <button
                    key={list.id}
                    type="button"
                    className={`chip chip--set${on ? ' is-on' : ''}`}
                    style={{ ['--set-color' as string]: list.color }}
                    aria-pressed={on}
                    onClick={() => void toggleInList(list.id, item.key)}
                  >
                    <span className="chip__dot" aria-hidden />
                    {list.name}
                  </button>
                )
              })}
            </div>
          ))}
          <button type="button" className="chip chip--ghost" onClick={() => openListPicker([item])}>
            <Plus size={14} aria-hidden />
            New set
          </button>
        </div>
      )}
    </div>
  )
}

/** Rating, tags, notes and links for a saved item. */
export function PersonalPanel({ item }: { item: CollectionItem }) {
  const { items } = useItems()
  const suggestions = useMemo(() => {
    const counts = new Map<string, number>()
    for (const i of items) for (const t of i.tags) counts.set(t, (counts.get(t) ?? 0) + 1)
    return [...counts.entries()].sort((a, b) => b[1] - a[1]).map(([t]) => t)
  }, [items])

  return (
    <section className="panel panel--personal" aria-labelledby="personal-title">
      <div className="panel__head">
        <h2 className="panel__title" id="personal-title">
          In your library
        </h2>
        <span className="muted small">Added {relativeTime(item.addedAt)}</span>
      </div>
      <div className="field">
        <span className="field__label" id={`rating-${item.key}`}>
          Your rating
        </span>
        <Stars
          value={item.rating}
          label="Your rating"
          onChange={(rating) => void updateItem(item.key, { rating })}
        />
      </div>
      <SetsField item={item} />
      <TagEditor
        tags={item.tags}
        suggestions={suggestions}
        onAdd={(tags) => void addTags([item.key], tags)}
        onRemove={(tag) => void removeTag([item.key], tag)}
      />
      <NotesField item={item} />
      <CustomLinksField item={item} />
    </section>
  )
}

export function WikiPanel({ wiki }: { wiki: WikiSummary }) {
  if (!wiki.extract) return null
  return (
    <section className="panel wiki" aria-labelledby="wiki-title">
      <h2 className="panel__title" id="wiki-title">
        About
      </h2>
      <div className="wiki__body">
        {wiki.thumbnail && <img className="wiki__img" src={wiki.thumbnail} alt="" loading="lazy" />}
        <p className="prose">{wiki.extract}</p>
      </div>
      <a className="inline-link small" {...linkProps(wiki.url)}>
        Read more on Wikipedia
      </a>
    </section>
  )
}

export function WebLinksPanel({ links }: { links: WebLink[] }) {
  if (!links.length) return null
  return (
    <section className="panel" aria-labelledby="web-links-title">
      <h2 className="panel__title" id="web-links-title">
        Links
      </h2>
      <ul className="web-links">
        {links.map((l) => (
          <li key={l.url}>
            <a className="chip chip--link" {...linkProps(l.url)}>
              {l.label}
              <ExternalLink size={12} aria-hidden />
            </a>
          </li>
        ))}
      </ul>
    </section>
  )
}

export function GenreChips({ genres }: { genres: string[] }) {
  if (!genres.length) return null
  return (
    <ul className="genre-chips" aria-label="Genres">
      {genres.map((g) => (
        <li key={g} className="chip chip--quiet">
          {g}
        </li>
      ))}
    </ul>
  )
}
