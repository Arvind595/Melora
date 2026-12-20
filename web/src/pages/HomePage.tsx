import { ArrowRight, AudioLines, ClipboardPaste, DatabaseBackup, Heart, Layers, Search, Shuffle } from 'lucide-react'
import { useMemo, useState } from 'react'
import { Link, useNavigate } from 'react-router'
import { ColumnChart, type ColumnDatum } from '../components/ColumnChart'
import { Cover } from '../components/Cover'
import { ArtistLinks, CardGrid, EntityCard } from '../components/Items'
import { OpenButton } from '../components/OpenButton'
import { Page } from '../components/Page'
import { sleeveInks } from '../lib/sleeve'
import { Stars } from '../components/Stars'
import { SectionHead } from '../components/States'
import { useItems, useLists } from '../hooks/useLibrary'
import { itemCoverSource } from '../lib/coverart'
import { plural, yearOf } from '../lib/format'
import { entityPath, type CollectionItem } from '../lib/types'

const SUGGESTIONS = [
  'Bohemian Rhapsody',
  'Kesariya',
  'Daft Punk',
  'A.R. Rahman',
  'Blue Train',
  'Coldplay',
]

function joinCounts(parts: string[]): string {
  if (parts.length <= 1) return parts.join('')
  return `${parts.slice(0, -1).join(', ')} and ${parts.at(-1)}`
}

function useStats(items: CollectionItem[]) {
  return useMemo(() => {
    const songs = items.filter((i) => i.type === 'recording').length
    const albums = items.filter((i) => i.type === 'release-group').length
    const artists = items.filter((i) => i.type === 'artist').length

    const decades = new Map<number, number>()
    for (const item of items) {
      if (item.type === 'artist') continue
      const y = yearOf(item.date)
      if (!y) continue
      const d = Math.floor(y / 10) * 10
      decades.set(d, (decades.get(d) ?? 0) + 1)
    }
    const dated = [...decades.values()].reduce((a, b) => a + b, 0)
    const decadeData: ColumnDatum[] = []
    if (decades.size) {
      const keys = [...decades.keys()]
      for (let d = Math.min(...keys); d <= Math.max(...keys); d += 10) {
        decadeData.push({
          label: `’${String(d).slice(2)}`,
          title: `${d}s`,
          value: decades.get(d) ?? 0,
        })
      }
    }
    const topDecade = [...decades.entries()].sort((a, b) => b[1] - a[1])[0]

    const artistCounts = new Map<string, { id: string; name: string; count: number }>()
    const bump = (id: string, name: string) => {
      const entry = artistCounts.get(id) ?? { id, name, count: 0 }
      entry.count++
      artistCounts.set(id, entry)
    }
    for (const item of items) {
      if (item.type === 'artist') bump(item.mbid, item.title)
      else for (const a of item.artists) bump(a.id, a.name)
    }
    const artistImages = new Map<string, string>()
    for (const item of items)
      if (item.type === 'artist' && item.imageUrl) artistImages.set(item.mbid, item.imageUrl)
    const topArtists = [...artistCounts.values()]
      .sort((a, b) => b.count - a.count || a.name.localeCompare(b.name))
      .slice(0, 8)

    const tagCounts = new Map<string, number>()
    for (const item of items)
      for (const t of item.tags) tagCounts.set(t, (tagCounts.get(t) ?? 0) + 1)
    const tags = [...tagCounts.entries()].sort((a, b) => b[1] - a[1]).slice(0, 24)

    const parts: string[] = []
    if (songs) parts.push(plural(songs, 'song'))
    if (albums) parts.push(plural(albums, 'album'))
    if (artists) parts.push(plural(artists, 'artist'))
    let summary = `${joinCounts(parts)} so far.`
    if (topDecade && dated >= 4 && topDecade[1] / dated >= 0.35)
      summary += ` Most of it is from the ${topDecade[0]}s.`
    if (topArtists[0] && topArtists[0].count >= 3)
      summary += ` ${topArtists[0].name} turns up most often.`

    return { songs, albums, artists, decadeData, topArtists, artistImages, tags, summary }
  }, [items])
}

function Rediscover({ items }: { items: CollectionItem[] }) {
  const [seed, setSeed] = useState(() => Math.random())
  const pool = items.filter((i) => i.type !== 'artist')
  if (pool.length < 2) return null
  const item = pool[Math.floor(seed * pool.length) % pool.length]
  return (
    <section
      className="rediscover"
      aria-labelledby="rediscover-title"
      style={{ ['--tint' as string]: sleeveInks(item.mbid)[0] }}
    >
      <Link
        to={entityPath(item.type, item.mbid)}
        className="rediscover__art"
        tabIndex={-1}
        aria-hidden
      >
        <Cover source={itemCoverSource(item)} title={item.title} size={500} />
      </Link>
      <div className="rediscover__text">
        <h2 className="rediscover__label" id="rediscover-title">
          Rediscover
        </h2>
        <Link to={entityPath(item.type, item.mbid)} className="rediscover__title display">
          {item.title}
        </Link>
        <p className="rediscover__by">
          <ArtistLinks artists={item.artists} credit={item.artistCredit} />
        </p>
        {item.rating > 0 && <Stars value={item.rating} size={16} />}
        {item.notes && <p className="rediscover__notes">{item.notes}</p>}
        <div className="rediscover__actions">
          <OpenButton entity={item} />
          <button type="button" className="btn btn--ghost" onClick={() => setSeed(Math.random())}>
            <Shuffle size={16} aria-hidden />
            Pick another
          </button>
        </div>
      </div>
    </section>
  )
}

function Welcome() {
  const navigate = useNavigate()
  const [query, setQuery] = useState('')
  const search = (term: string) => navigate(`/search?q=${encodeURIComponent(term.trim())}`)

  return (
    <>
      <section className="discover-hero" aria-labelledby="discover-heading">
        <div className="discover-hero__art" aria-hidden="true">
          <div className="record-orbit record-orbit--outer" />
          <div className="record-orbit record-orbit--inner" />
          <div className="record-sleeve" />
          <div className="record-disc"><div className="record-label"><AudioLines /></div></div>
        </div>
        <div className="discover-hero__content">
          <h1 id="discover-heading">Find your<br /><em>next favourite.</em></h1>
          <p>Discover songs, albums and artists. Keep what you love in your own music library.</p>
          <form className="discover-search" onSubmit={(event) => {
            event.preventDefault()
            if (query.trim().length >= 2) void search(query)
          }}>
            <Search size={21} aria-hidden />
            <input aria-label="Find music" value={query} onChange={(event) => setQuery(event.target.value)} placeholder="Song, artist or album" enterKeyHint="search" />
            <button className="btn btn--primary" type="submit" disabled={query.trim().length < 2}>Search <ArrowRight size={16} aria-hidden /></button>
          </form>
        </div>
      </section>
      <section className="discover-suggestions" aria-labelledby="suggestions-heading">
        <h2 id="suggestions-heading">Try a search</h2>
        <div className="discover-suggestions__chips">
          {SUGGESTIONS.map((term) => (
            <button key={term} type="button" className="chip" onClick={() => void search(term)}>
              <Search size={14} aria-hidden /> {term}
            </button>
          ))}
        </div>
      </section>
      <section className="discover-shortcuts" aria-label="Collection shortcuts">
        <Link className="discover-card" to="/library">
          <span className="discover-card__icon"><Heart size={22} aria-hidden /></span>
          <span><strong>Your library</strong><small>Browse favourites, tags and ratings</small></span>
          <ArrowRight size={18} aria-hidden />
        </Link>
        <Link className="discover-card" to="/sets">
          <span className="discover-card__icon"><Layers size={22} aria-hidden /></span>
          <span><strong>Your sets</strong><small>Build collections for any mood</small></span>
          <ArrowRight size={18} aria-hidden />
        </Link>
        <Link className="discover-card" to="/import">
          <span className="discover-card__icon"><ClipboardPaste size={22} aria-hidden /></span>
          <span><strong>Import a list</strong><small>Find songs from a pasted list</small></span>
          <ArrowRight size={18} aria-hidden />
        </Link>
      </section>
      <Link className="inline-link discover-backup" to="/settings#data">
        <DatabaseBackup size={17} aria-hidden /> Restore a backup
      </Link>
    </>
  )
}

export function HomePage() {
  const { items, loaded } = useItems()
  const { lists } = useLists()
  const stats = useStats(items)
  const recent = useMemo(
    () => [...items].sort((a, b) => b.addedAt - a.addedAt).slice(0, 12),
    [items],
  )

  if (!loaded) return <Page title="Home">{null}</Page>
  if (!items.length) {
    return (
      <Page title="Home" className="discover">
        <Welcome />
      </Page>
    )
  }

  return (
    <Page title="Home" className="home">
      <section className="home-hero">
        <div className="crate" aria-hidden="true">
          {recent.slice(0, 7).map((item, i) => (
            <div key={item.key} className="crate__record" style={{ ['--i' as string]: i }}>
              <Cover
                source={itemCoverSource(item)}
                title={item.title}
                shape={item.type === 'artist' ? 'round' : 'square'}
              />
            </div>
          ))}
        </div>
        <div className="home-hero__text">
          <h1 className="home-hero__title display">Your collection</h1>
          <p className="home-hero__summary">{stats.summary}</p>
          <div className="home-hero__actions">
            <Link className="btn btn--primary" to="/library">
              Open library
            </Link>
            <Link className="btn" to="/import">
              <ClipboardPaste size={16} aria-hidden />
              Paste a list
            </Link>
          </div>
        </div>
      </section>

      <Rediscover items={items} />

      <section aria-labelledby="recent-title">
        <SectionHead title="Recently added" id="recent-title">
          <Link className="inline-link" to="/library">
            See all
          </Link>
        </SectionHead>
        <CardGrid label="Recently added">
          {recent.map((item) => (
            <EntityCard key={item.key} entity={item} />
          ))}
        </CardGrid>
      </section>

      <div className="home-split">
        {stats.decadeData.length > 1 && (
          <section className="panel" aria-labelledby="decades-title">
            <h2 className="panel__title" id="decades-title">
              Songs and albums by decade
            </h2>
            <ColumnChart
              data={stats.decadeData}
              unit={['item', 'items']}
              caption="Saved songs and albums by decade of first release"
            />
          </section>
        )}
        {stats.topArtists.length > 0 && (
          <section className="panel" aria-labelledby="top-artists-title">
            <h2 className="panel__title" id="top-artists-title">
              Artists you keep coming back to
            </h2>
            <ol className="rank-list">
              {stats.topArtists.map((a) => (
                <li key={a.id}>
                  <Cover
                    shape="round"
                    className="rank-list__avatar"
                    source={{ type: 'artist', mbid: a.id, imageUrl: stats.artistImages.get(a.id) }}
                    title={a.name}
                  />
                  <Link className="rank-list__name" to={entityPath('artist', a.id)}>
                    {a.name}
                  </Link>
                  <span className="rank-list__count tabular">{plural(a.count, 'item')}</span>
                </li>
              ))}
            </ol>
          </section>
        )}
      </div>

      {stats.tags.length > 0 && (
        <section aria-labelledby="tags-title">
          <SectionHead title="Your tags" id="tags-title" />
          <ul className="chip-row">
            {stats.tags.map(([tag, count]) => (
              <li key={tag}>
                <Link className="chip" to={`/library?tag=${encodeURIComponent(tag)}`}>
                  {tag}
                  <span className="chip__count tabular">{count}</span>
                </Link>
              </li>
            ))}
          </ul>
        </section>
      )}

      {lists.length > 0 && (
        <section aria-labelledby="sets-title">
          <SectionHead title="Your sets" id="sets-title">
            <Link className="inline-link" to="/sets">
              All sets
            </Link>
          </SectionHead>
          <ul className="chip-row">
            {lists.slice(0, 12).map((list) => (
              <li key={list.id}>
                <Link className="chip chip--list" to={`/sets/${list.id}`}>
                  <span className="chip__swatch" style={{ background: list.color }} aria-hidden />
                  {list.name}
                  <span className="chip__count tabular">{list.itemKeys.length}</span>
                </Link>
              </li>
            ))}
          </ul>
        </section>
      )}
    </Page>
  )
}
