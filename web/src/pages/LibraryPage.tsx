import {
  CheckSquare,
  Layers,
  LayoutGrid,
  List as ListIcon,
  Search,
  Settings2,
  Share,
  Tag,
  Trash2,
  X,
} from 'lucide-react'
import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { Link, useSearchParams } from 'react-router'
import { Dialog } from '../components/Dialog'
import { EntityRow } from '../components/EntityRow'
import { ExportDialog } from '../components/ExportDialog'
import { groupSets } from '../lib/sets'
import { TagManagerDialog } from '../components/TagManagerDialog'
import { CardGrid, EntityCard, SongList } from '../components/Items'
import { Page, PageHeader } from '../components/Page'
import { EmptyState } from '../components/States'
import { Tabs, type TabItem } from '../components/Tabs'
import { useActions } from '../context/actions'
import { useItems, useLists } from '../hooks/useLibrary'
import { addTags, normalizeTag } from '../lib/collection'
import { plural, yearOf } from '../lib/format'
import { updateSettings, useSettings, type LibrarySort } from '../lib/settings'
import { matchesQuery, normalize } from '../lib/text'
import type { CollectionItem, ItemType } from '../lib/types'

type TypeFilter = 'all' | 'songs' | 'albums' | 'artists'
const TYPE_MAP: Record<Exclude<TypeFilter, 'all'>, ItemType> = {
  songs: 'recording',
  albums: 'release-group',
  artists: 'artist',
}

const SORTS: Array<{ value: LibrarySort; label: string }> = [
  { value: 'added-desc', label: 'Recently added' },
  { value: 'added-asc', label: 'Oldest added' },
  { value: 'title', label: 'Title A–Z' },
  { value: 'artist', label: 'Artist A–Z' },
  { value: 'year-desc', label: 'Newest release' },
  { value: 'year-asc', label: 'Oldest release' },
  { value: 'rating', label: 'Highest rated' },
]

const PAGE = 120

function sortKey(item: CollectionItem, sort: LibrarySort): string {
  if (sort === 'artist') {
    if (item.type === 'artist') return normalize(item.sortName ?? item.title)
    return `${normalize(item.artistCredit)} ${normalize(item.title)}`
  }
  return normalize(item.title)
}

function itemYear(item: CollectionItem): number | undefined {
  return item.type === 'artist' ? yearOf(item.lifeSpan?.begin) : yearOf(item.date)
}

function haystack(item: CollectionItem): string {
  const base = `${item.title} ${item.tags.join(' ')} ${item.genres.join(' ')} ${item.notes}`
  if (item.type === 'artist') return base
  return `${base} ${item.artistCredit} ${item.type === 'recording' ? (item.album ?? '') : ''}`
}

function letterOf(key: string): string {
  const c = key.charAt(0).toUpperCase()
  return /[A-Z]/.test(c) ? c : '#'
}

function sortItems(items: CollectionItem[], sort: LibrarySort): CollectionItem[] {
  const copy = [...items]
  const collator = new Intl.Collator(undefined, { sensitivity: 'base', numeric: true })
  switch (sort) {
    case 'added-desc':
      return copy.sort((a, b) => b.addedAt - a.addedAt)
    case 'added-asc':
      return copy.sort((a, b) => a.addedAt - b.addedAt)
    case 'rating':
      return copy.sort((a, b) => b.rating - a.rating || b.addedAt - a.addedAt)
    case 'year-desc':
    case 'year-asc': {
      const dir = sort === 'year-desc' ? -1 : 1
      return copy.sort((a, b) => {
        const ya = itemYear(a)
        const yb = itemYear(b)
        if (ya === undefined && yb === undefined) return 0
        if (ya === undefined) return 1
        if (yb === undefined) return -1
        return (ya - yb) * dir
      })
    }
    default: {
      const keyed = copy.map((item) => ({ item, key: sortKey(item, sort) }))
      keyed.sort((a, b) => collator.compare(a.key, b.key))
      return keyed.map((k) => k.item)
    }
  }
}

function TagDialog({
  open,
  count,
  onClose,
  onApply,
}: {
  open: boolean
  count: number
  onClose: () => void
  onApply: (tags: string[]) => void
}) {
  const [value, setValue] = useState('')
  const tags = value.split(',').map(normalizeTag).filter(Boolean)
  return (
    <Dialog
      open={open}
      onClose={onClose}
      title={`Tag ${plural(count, 'item')}`}
      size="sm"
      footer={
        <>
          <button type="button" className="btn btn--ghost" onClick={onClose}>
            Cancel
          </button>
          <button
            type="button"
            className="btn btn--primary"
            disabled={!tags.length}
            onClick={() => {
              onApply(tags)
              setValue('')
            }}
          >
            Add {tags.length > 1 ? 'tags' : 'tag'}
          </button>
        </>
      }
    >
      <label className="field">
        <span className="field__label">Tags, separated by commas</span>
        <input
          className="input"
          value={value}
          data-autofocus
          placeholder="road trip, 90s"
          onChange={(e) => setValue(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === 'Enter' && tags.length) {
              onApply(tags)
              setValue('')
            }
          }}
        />
      </label>
    </Dialog>
  )
}

export function LibraryPage() {
  const { items, loaded } = useItems()
  const { lists } = useLists()
  const settings = useSettings()
  const { openListPicker, remove } = useActions()
  const [params, setParams] = useSearchParams()
  const typeParam = (params.get('type') ?? 'all') as TypeFilter
  const type: TypeFilter = ['all', 'songs', 'albums', 'artists'].includes(typeParam)
    ? typeParam
    : 'all'
  const filter = params.get('q') ?? ''
  const activeTags = params.getAll('tag')
  const minRating = Number(params.get('rating') ?? 0) || 0
  const setFilter = params.get('set') ?? ''
  const sort = settings.librarySort
  const view = settings.libraryView

  const [selecting, setSelecting] = useState(false)
  const [selected, setSelected] = useState<Set<string>>(new Set())
  const lastClicked = useRef<number | null>(null)
  const [paging, setPaging] = useState<{ view: string; limit: number }>({ view: '', limit: PAGE })
  const [tagDialog, setTagDialog] = useState(false)
  const [tagManager, setTagManager] = useState(false)
  const [exportTarget, setExportTarget] = useState<'view' | 'selection' | null>(null)
  const pendingScroll = useRef<string | null>(null)
  const sentinel = useRef<HTMLDivElement>(null)

  const setParam = useCallback(
    (key: string, value: string | string[] | null) => {
      const p = new URLSearchParams(params)
      p.delete(key)
      if (Array.isArray(value)) for (const v of value) p.append(key, v)
      else if (value) p.set(key, value)
      setParams(p, { replace: true })
    },
    [params, setParams],
  )

  const counts = useMemo(() => {
    const c = { all: items.length, songs: 0, albums: 0, artists: 0 }
    for (const i of items) {
      if (i.type === 'recording') c.songs++
      else if (i.type === 'release-group') c.albums++
      else c.artists++
    }
    return c
  }, [items])

  const allTags = useMemo(() => {
    const m = new Map<string, number>()
    for (const i of items) for (const t of i.tags) m.set(t, (m.get(t) ?? 0) + 1)
    return [...m.entries()].sort((a, b) => b[1] - a[1])
  }, [items])

  const tagKey = activeTags.join('\n')
  const setKeys = useMemo(() => {
    if (!setFilter) return null
    if (setFilter === '__none') return new Set(lists.flatMap((l) => l.itemKeys))
    return new Set(lists.find((l) => l.id === setFilter)?.itemKeys ?? [])
  }, [setFilter, lists])
  const visible = useMemo(() => {
    const tags = tagKey ? tagKey.split('\n') : []
    let list = items
    if (type !== 'all') list = list.filter((i) => i.type === TYPE_MAP[type])
    if (setKeys)
      list = list.filter((i) => (setFilter === '__none' ? !setKeys.has(i.key) : setKeys.has(i.key)))
    if (tags.length) list = list.filter((i) => tags.every((t) => i.tags.includes(t)))
    if (minRating) list = list.filter((i) => i.rating >= minRating)
    if (filter.trim()) list = list.filter((i) => matchesQuery(haystack(i), filter))
    return sortItems(list, sort)
  }, [items, type, tagKey, minRating, filter, sort, setKeys, setFilter])

  // Paging restarts whenever the view (filters, sort, type) changes.
  const viewKey = [type, filter, sort, minRating, tagKey, setFilter].join('|')
  const limit = paging.view === viewKey ? paging.limit : PAGE
  const setLimit = useCallback(
    (next: (n: number) => number) =>
      setPaging((p) => ({ view: viewKey, limit: next(p.view === viewKey ? p.limit : PAGE) })),
    [viewKey],
  )

  useEffect(() => {
    const el = sentinel.current
    if (!el || limit >= visible.length) return
    const observer = new IntersectionObserver(
      (entries) => {
        if (entries.some((e) => e.isIntersecting)) setLimit((n) => n + PAGE)
      },
      { rootMargin: '800px' },
    )
    observer.observe(el)
    return () => observer.disconnect()
  }, [visible.length, limit, setLimit])

  const alphabetical = sort === 'title' || sort === 'artist'
  const letters = useMemo(() => {
    if (!alphabetical) return new Map<string, number>()
    const map = new Map<string, number>()
    visible.forEach((item, index) => {
      const l = letterOf(sortKey(item, sort))
      if (!map.has(l)) map.set(l, index)
    })
    return map
  }, [visible, alphabetical, sort])

  // After rendering more items for an A–Z jump, scroll to the letter.
  useEffect(() => {
    const letter = pendingScroll.current
    if (!letter) return
    const el = document.getElementById(`letter-${letter}`)
    if (el) {
      pendingScroll.current = null
      el.scrollIntoView({ behavior: 'smooth', block: 'start' })
    }
  }, [limit])

  const jumpTo = (letter: string) => {
    const index = letters.get(letter)
    if (index === undefined) return
    const el = document.getElementById(`letter-${letter}`)
    if (el) {
      el.scrollIntoView({ behavior: 'smooth', block: 'start' })
      return
    }
    pendingScroll.current = letter
    setLimit((n) => Math.max(n, index + PAGE))
  }

  const toggle = (index: number, key: string, shiftKey: boolean) => {
    setSelected((prev) => {
      const next = new Set(prev)
      if (shiftKey && lastClicked.current !== null) {
        const [a, b] = [lastClicked.current, index].sort((x, y) => x - y)
        const on = !prev.has(key)
        for (let i = a; i <= b; i++) {
          const k = visible[i]?.key
          if (!k) continue
          if (on) next.add(k)
          else next.delete(k)
        }
      } else if (next.has(key)) next.delete(key)
      else next.add(key)
      return next
    })
    lastClicked.current = index
  }

  const exitSelection = () => {
    setSelecting(false)
    setSelected(new Set())
    lastClicked.current = null
  }

  const selectedItems = visible.filter((i) => selected.has(i.key))
  const shown = visible.slice(0, limit)
  const anchorFor = (index: number): string | undefined => {
    if (!alphabetical) return undefined
    const l = letterOf(sortKey(visible[index], sort))
    return letters.get(l) === index ? `letter-${l}` : undefined
  }

  const typeTabs: TabItem<TypeFilter>[] = [
    { value: 'all', label: 'All', count: counts.all },
    { value: 'songs', label: 'Songs', count: counts.songs },
    { value: 'albums', label: 'Albums', count: counts.albums },
    { value: 'artists', label: 'Artists', count: counts.artists },
  ]

  if (loaded && !items.length) {
    return (
      <Page title="Library">
        <PageHeader title="Library" />
        <EmptyState
          title="Your library is empty"
          actions={
            <>
              <Link className="btn btn--primary" to="/search">
                <Search size={16} aria-hidden />
                Search for music
              </Link>
              <Link className="btn" to="/import">
                Paste a list
              </Link>
            </>
          }
        >
          <p>Songs, albums and artists you save with the heart button appear here.</p>
        </EmptyState>
      </Page>
    )
  }

  const filtersActive = !!(filter || activeTags.length || minRating || setFilter)
  const viewName =
    setFilter && setFilter !== '__none'
      ? (lists.find((l) => l.id === setFilter)?.name ?? 'Library')
      : activeTags.length
        ? activeTags.join(', ')
        : 'Library'

  return (
    <Page title="Library" className="library">
      <PageHeader
        title="Library"
        actions={
          selecting ? (
            <button type="button" className="btn" onClick={exitSelection}>
              <X size={16} aria-hidden />
              Done
            </button>
          ) : (
            <button
              type="button"
              className="btn btn--ghost"
              onClick={() => setSelecting(true)}
              disabled={!visible.length}
            >
              <CheckSquare size={16} aria-hidden />
              Select
            </button>
          )
        }
      />

      <div className="toolbar">
        <Tabs
          items={typeTabs}
          value={type}
          onChange={(v) => setParam('type', v === 'all' ? null : v)}
          label="Item type"
        />
        <div className="toolbar__right">
          <label className="filter-input">
            <Search size={16} aria-hidden />
            <span className="visually-hidden">Filter your library</span>
            <input
              type="search"
              placeholder="Filter by title, artist, tag or note"
              value={filter}
              onChange={(e) => setParam('q', e.target.value || null)}
            />
          </label>
          <label className="select-wrap">
            <span className="visually-hidden">Sort</span>
            <select
              className="select"
              value={sort}
              onChange={(e) => updateSettings({ librarySort: e.target.value as LibrarySort })}
            >
              {SORTS.map((s) => (
                <option key={s.value} value={s.value}>
                  {s.label}
                </option>
              ))}
            </select>
          </label>
          <label className="select-wrap">
            <span className="visually-hidden">Minimum rating</span>
            <select
              className="select"
              value={minRating}
              onChange={(e) => setParam('rating', e.target.value === '0' ? null : e.target.value)}
            >
              <option value={0}>Any rating</option>
              {[5, 4, 3, 2, 1].map((n) => (
                <option key={n} value={n}>
                  {n === 5 ? '5 stars' : `${n}+ stars`}
                </option>
              ))}
            </select>
          </label>
          {lists.length > 0 && (
            <label className="select-wrap">
              <span className="visually-hidden">Set</span>
              <select
                className="select"
                value={setFilter}
                onChange={(e) => setParam('set', e.target.value || null)}
              >
                <option value="">All sets</option>
                <option value="__none">Not in any set</option>
                {groupSets(lists).map(({ group, sets }) => (
                  <optgroup key={group || 'ungrouped'} label={group || 'Sets'}>
                    {sets.map((l) => (
                      <option key={l.id} value={l.id}>
                        {l.name}
                      </option>
                    ))}
                  </optgroup>
                ))}
              </select>
            </label>
          )}
          <div className="view-toggle" role="group" aria-label="Layout">
            <button
              type="button"
              className={`btn btn--icon${view === 'grid' ? ' is-active' : ''}`}
              aria-pressed={view === 'grid'}
              aria-label="Grid"
              onClick={() => updateSettings({ libraryView: 'grid' })}
            >
              <LayoutGrid size={18} aria-hidden />
            </button>
            <button
              type="button"
              className={`btn btn--icon${view === 'list' ? ' is-active' : ''}`}
              aria-pressed={view === 'list'}
              aria-label="List"
              onClick={() => updateSettings({ libraryView: 'list' })}
            >
              <ListIcon size={18} aria-hidden />
            </button>
          </div>
        </div>
      </div>

      {allTags.length > 0 && (
        <div className="tag-filter" role="group" aria-label="Filter by tag">
          <Tag size={16} aria-hidden className="tag-filter__icon" />
          <button type="button" className="chip chip--ghost" onClick={() => setTagManager(true)}>
            <Settings2 size={14} aria-hidden />
            Manage
          </button>
          {allTags.slice(0, 30).map(([tag, n]) => {
            const on = activeTags.includes(tag)
            return (
              <button
                key={tag}
                type="button"
                className={`chip chip--toggle${on ? ' is-on' : ''}`}
                aria-pressed={on}
                onClick={() =>
                  setParam('tag', on ? activeTags.filter((t) => t !== tag) : [...activeTags, tag])
                }
              >
                {tag}
                <span className="chip__count tabular">{n}</span>
              </button>
            )
          })}
        </div>
      )}

      <div className="results-meta">
        <span>{plural(visible.length, 'item')}</span>
        {filtersActive && (
          <button
            type="button"
            className="link-btn"
            onClick={() => {
              const p = new URLSearchParams(params)
              p.delete('q')
              p.delete('tag')
              p.delete('rating')
              p.delete('set')
              setParams(p, { replace: true })
            }}
          >
            Clear filters
          </button>
        )}
        {!selecting && visible.length > 0 && (
          <button type="button" className="link-btn" onClick={() => setExportTarget('view')}>
            Export {filtersActive ? 'these' : 'all'}
          </button>
        )}
        {selecting && (
          <button
            type="button"
            className="link-btn"
            onClick={() =>
              setSelected((prev) =>
                prev.size === visible.length ? new Set() : new Set(visible.map((i) => i.key)),
              )
            }
          >
            {selected.size === visible.length ? 'Select none' : `Select all ${visible.length}`}
          </button>
        )}
      </div>

      {visible.length === 0 ? (
        <EmptyState title="Nothing matches these filters">
          <p>Try another word, or clear the filters.</p>
        </EmptyState>
      ) : (
        <div className={`library__body${alphabetical && visible.length > 24 ? ' has-rail' : ''}`}>
          {view === 'grid' ? (
            <CardGrid label="Library items">
              {shown.map((item, index) => (
                <EntityCard
                  key={item.key}
                  entity={item}
                  anchorId={anchorFor(index)}
                  selection={
                    selecting
                      ? {
                          selected: selected.has(item.key),
                          onToggle: (e) => toggle(index, item.key, e.shiftKey),
                        }
                      : undefined
                  }
                />
              ))}
            </CardGrid>
          ) : (
            <SongList label="Library items">
              {shown.map((item, index) => (
                <EntityRow
                  key={item.key}
                  entity={item}
                  anchorId={anchorFor(index)}
                  selection={
                    selecting
                      ? {
                          selected: selected.has(item.key),
                          onToggle: (e) => toggle(index, item.key, e.shiftKey),
                        }
                      : undefined
                  }
                />
              ))}
            </SongList>
          )}
          {alphabetical && visible.length > 24 && (
            <nav className="az-rail" aria-label="Jump to letter">
              {'#ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('').map((l) => (
                <button
                  key={l}
                  type="button"
                  className="az-rail__letter"
                  disabled={!letters.has(l)}
                  aria-label={l === '#' ? 'Numbers and symbols' : `Jump to ${l}`}
                  onClick={() => jumpTo(l)}
                >
                  {l}
                </button>
              ))}
            </nav>
          )}
          <div ref={sentinel} aria-hidden="true" />
        </div>
      )}

      {selecting && selectedItems.length > 0 && (
        <div className="bulk-bar" role="toolbar" aria-label="Selected items">
          <span className="bulk-bar__count">{selectedItems.length} selected</span>
          <button
            type="button"
            className="btn btn--sm"
            onClick={() => openListPicker(selectedItems)}
          >
            <Layers size={16} aria-hidden />
            Add to set
          </button>
          <button type="button" className="btn btn--sm" onClick={() => setTagDialog(true)}>
            <Tag size={16} aria-hidden />
            Tag
          </button>
          <button
            type="button"
            className="btn btn--sm"
            onClick={() => setExportTarget('selection')}
          >
            <Share size={16} aria-hidden />
            Export
          </button>
          <button
            type="button"
            className="btn btn--sm btn--danger"
            onClick={() => {
              void remove(
                selectedItems.map((i) => i.key),
                plural(selectedItems.length, 'item'),
              )
              setSelected(new Set())
            }}
          >
            <Trash2 size={16} aria-hidden />
            Remove
          </button>
        </div>
      )}

      <TagManagerDialog open={tagManager} onClose={() => setTagManager(false)} tags={allTags} />
      <ExportDialog
        open={exportTarget !== null}
        onClose={() => setExportTarget(null)}
        name={exportTarget === 'selection' ? `${viewName} selection` : viewName}
        items={exportTarget === 'selection' ? selectedItems : visible}
      />
      <TagDialog
        open={tagDialog}
        count={selectedItems.length}
        onClose={() => setTagDialog(false)}
        onApply={(tags) => {
          void addTags(
            selectedItems.map((i) => i.key),
            tags,
          )
          setTagDialog(false)
        }}
      />
    </Page>
  )
}
