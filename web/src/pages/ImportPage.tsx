import { Check, CircleAlert, CircleX, ClipboardPaste, Play, Square } from 'lucide-react'
import { useMemo, useRef, useState } from 'react'
import { Link } from 'react-router'
import { Cover } from '../components/Cover'
import { Page, PageHeader } from '../components/Page'
import { Spinner } from '../components/States'
import { Tabs } from '../components/Tabs'
import { useToast } from '../context/toast'
import { useLists } from '../hooks/useLibrary'
import { addToList, createList, enrichItem, saveEntities } from '../lib/collection'
import { itemCoverSource } from '../lib/coverart'
import { errorMessage, isAbortError } from '../lib/http'
import { matchLine, type MatchCandidate } from '../lib/musicbrainz/api'
import type { SearchKind } from '../lib/musicbrainz/query'
import { updateSettings, useSettings, getSettings } from '../lib/settings'
import { parseImportText, type ParsedLine } from '../lib/text'
import { TYPE_LABEL, type MusicEntity } from '../lib/types'

type Kind = 'songs' | 'albums' | 'artists'
const KIND_MAP: Record<Kind, SearchKind> = {
  songs: 'recording',
  albums: 'release-group',
  artists: 'artist',
}

interface Row {
  line: ParsedLine
  status: 'pending' | 'matching' | 'done' | 'error'
  candidates: MatchCandidate[]
  choice: number
  include: boolean
  error?: string
}

const SAMPLE = `Queen - Bohemian Rhapsody
A.R. Rahman - Jai Ho
Arijit Singh - Kesariya
Coldplay - Yellow
Daft Punk - Get Lucky`

function confidenceLabel(c: number): { label: string; tone: 'good' | 'check' | 'weak' } {
  if (c >= 0.8) return { label: 'Good match', tone: 'good' }
  if (c >= 0.55) return { label: 'Check this', tone: 'check' }
  return { label: 'Weak match', tone: 'weak' }
}

function describe(entity: MusicEntity): string {
  if (entity.type === 'artist')
    return [entity.disambiguation, entity.country].filter(Boolean).join(', ')
  const parts = [entity.artistCredit]
  if (entity.type === 'recording' && entity.album) parts.push(entity.album)
  if (entity.date) parts.push(entity.date.slice(0, 4))
  return parts.join(', ')
}

export function ImportPage() {
  const settings = useSettings()
  const toast = useToast()
  const { lists } = useLists()
  const [text, setText] = useState('')
  const [kind, setKind] = useState<Kind>('songs')
  const [rows, setRows] = useState<Row[]>([])
  const [running, setRunning] = useState(false)
  const [tag, setTag] = useState('')
  const [listTarget, setListTarget] = useState('')
  const [newListName, setNewListName] = useState('')
  const [saving, setSaving] = useState(false)
  const controller = useRef<AbortController | null>(null)

  const parsed = useMemo(
    () => parseImportText(text, kind === 'artists' ? 'artist-only' : settings.importOrder),
    [text, kind, settings.importOrder],
  )
  const done = rows.filter((r) => r.status === 'done' || r.status === 'error').length
  const remaining = rows.length - done
  const chosen = rows.filter((r) => r.include && r.status === 'done' && r.candidates[r.choice])

  const start = async () => {
    controller.current?.abort()
    const ctrl = new AbortController()
    controller.current = ctrl
    const initial: Row[] = parsed
      .slice(0, 500)
      .map((line) => ({ line, status: 'pending', candidates: [], choice: 0, include: false }))
    setRows(initial)
    setRunning(true)
    for (let i = 0; i < initial.length; i++) {
      if (ctrl.signal.aborted) break
      setRows((rs) => rs.map((r, j) => (j === i ? { ...r, status: 'matching' } : r)))
      try {
        const line = initial[i].line
        const candidates = await matchLine(KIND_MAP[kind], line.title, line.artist, {
          signal: ctrl.signal,
          priority: -1,
        })
        const top = candidates[0]
        setRows((rs) =>
          rs.map((r, j) =>
            j === i
              ? {
                  ...r,
                  status: 'done',
                  candidates,
                  choice: 0,
                  include: !!top && top.confidence >= 0.55,
                }
              : r,
          ),
        )
      } catch (error) {
        if (isAbortError(error)) break
        setRows((rs) =>
          rs.map((r, j) => (j === i ? { ...r, status: 'error', error: errorMessage(error) } : r)),
        )
      }
    }
    setRunning(false)
  }

  const stop = () => {
    controller.current?.abort()
    setRunning(false)
    setRows((rs) => rs.map((r) => (r.status === 'matching' ? { ...r, status: 'pending' } : r)))
  }

  const saveAll = async () => {
    setSaving(true)
    try {
      const entities = chosen.map((r) => r.candidates[r.choice].entity)
      const keys = await saveEntities(entities, { tags: tag ? [tag] : [] })
      let listName = ''
      if (listTarget === '__new' && newListName.trim()) {
        const list = await createList(newListName, '', keys)
        listName = list.name
      } else if (listTarget) {
        await addToList(listTarget, keys)
        listName = lists.find((l) => l.id === listTarget)?.name ?? ''
      }
      const s = getSettings()
      if (s.enrichOnSave) for (const key of keys) enrichItem(key, s.wikiLang).catch(() => {})
      toast({
        message: `Saved ${keys.length} ${keys.length === 1 ? 'item' : 'items'}${listName ? ` to “${listName}”` : ''}`,
      })
      setRows([])
      setText('')
    } catch {
      toast({ message: 'Saving failed. Your browser storage may be full.', tone: 'error' })
    } finally {
      setSaving(false)
    }
  }

  const label = TYPE_LABEL[KIND_MAP[kind]]

  return (
    <Page title="Import" className="import">
      <PageHeader title="Import a list">
        <p>
          Paste one {label.one.toLowerCase()} per line, for example from a playlist export or your
          notes. Each line is matched on MusicBrainz, one per second, and you review the matches
          before saving.
        </p>
      </PageHeader>

      {rows.length === 0 ? (
        <section className="panel import__input">
          <div className="import__options">
            <Tabs
              label="What are you importing?"
              value={kind}
              onChange={setKind}
              items={[
                { value: 'songs', label: 'Songs' },
                { value: 'albums', label: 'Albums' },
                { value: 'artists', label: 'Artists' },
              ]}
            />
            {kind !== 'artists' && (
              <label className="select-wrap">
                <span className="field__label">Line format</span>
                <select
                  className="select"
                  value={settings.importOrder}
                  onChange={(e) =>
                    updateSettings({ importOrder: e.target.value as typeof settings.importOrder })
                  }
                >
                  <option value="artist-title">Artist - Title</option>
                  <option value="title-artist">Title - Artist</option>
                </select>
              </label>
            )}
          </div>
          <label className="field">
            <span className="field__label">Your list</span>
            <textarea
              className="textarea textarea--code"
              rows={12}
              value={text}
              spellCheck={false}
              placeholder={kind === 'artists' ? 'Radiohead\nA.R. Rahman\nNorah Jones' : SAMPLE}
              onChange={(e) => setText(e.target.value)}
            />
          </label>
          <div className="import__bar">
            <span className="muted">
              {parsed.length
                ? `${parsed.length} ${parsed.length === 1 ? 'line' : 'lines'}, about ${Math.ceil(parsed.length * 1.1)} seconds to match`
                : 'Lines starting with # are ignored.'}
            </span>
            {!text && (
              <button
                type="button"
                className="btn btn--ghost"
                onClick={() =>
                  setText(kind === 'artists' ? 'Radiohead\nA.R. Rahman\nNorah Jones' : SAMPLE)
                }
              >
                <ClipboardPaste size={16} aria-hidden />
                Use an example
              </button>
            )}
            <button
              type="button"
              className="btn btn--primary"
              disabled={!parsed.length}
              onClick={() => void start()}
            >
              <Play size={16} aria-hidden />
              Find matches
            </button>
          </div>
          {parsed.length > 500 && (
            <p className="muted small">Only the first 500 lines are matched at a time.</p>
          )}
        </section>
      ) : (
        <>
          <div className="import__progress" role="status">
            <div className="progress" aria-hidden="true">
              <span style={{ width: `${(done / rows.length) * 100}%` }} />
            </div>
            <span>
              {running
                ? `Matching ${done + 1} of ${rows.length}, about ${Math.ceil(remaining * 1.1)} seconds left`
                : `${chosen.length} of ${rows.length} ready to save`}
            </span>
            {running ? (
              <button type="button" className="btn btn--sm" onClick={stop}>
                <Square size={14} aria-hidden />
                Stop
              </button>
            ) : (
              <button type="button" className="btn btn--sm btn--ghost" onClick={() => setRows([])}>
                Start over
              </button>
            )}
          </div>

          <ul className="match-list">
            {rows.map((row, i) => {
              const c = row.candidates[row.choice]
              const conf = c ? confidenceLabel(c.confidence) : undefined
              return (
                <li key={i} className={`match${row.include ? ' is-included' : ''}`}>
                  <input
                    type="checkbox"
                    className="checkbox"
                    aria-label={`Include line ${i + 1}`}
                    checked={row.include}
                    disabled={!c}
                    onChange={(e) =>
                      setRows((rs) =>
                        rs.map((r, j) => (j === i ? { ...r, include: e.target.checked } : r)),
                      )
                    }
                  />
                  <div className="match__line">
                    <span className="match__raw">{row.line.raw}</span>
                    {row.status === 'matching' && <Spinner label="Matching" />}
                    {row.status === 'error' && <span className="match__err">{row.error}</span>}
                    {row.status === 'done' && !c && (
                      <span className="match__none">
                        <CircleX size={14} aria-hidden /> No match
                      </span>
                    )}
                  </div>
                  {c && (
                    <div className="match__result">
                      <Cover
                        className="match__cover"
                        shape={c.entity.type === 'artist' ? 'round' : 'square'}
                        source={itemCoverSource(c.entity)}
                        title={c.entity.title}
                      />
                      <div className="match__text">
                        {row.candidates.length > 1 ? (
                          <select
                            className="select select--inline"
                            aria-label={`Match for line ${i + 1}`}
                            value={row.choice}
                            onChange={(e) =>
                              setRows((rs) =>
                                rs.map((r, j) =>
                                  j === i
                                    ? { ...r, choice: Number(e.target.value), include: true }
                                    : r,
                                ),
                              )
                            }
                          >
                            {row.candidates.map((cand, k) => (
                              <option key={cand.entity.mbid} value={k}>
                                {cand.entity.title} ({describe(cand.entity) || 'no details'})
                              </option>
                            ))}
                          </select>
                        ) : (
                          <span className="match__title">{c.entity.title}</span>
                        )}
                        <span className="match__desc">{describe(c.entity)}</span>
                      </div>
                      {conf && (
                        <span className={`confidence confidence--${conf.tone}`}>
                          {conf.tone === 'good' ? (
                            <Check size={14} aria-hidden />
                          ) : (
                            <CircleAlert size={14} aria-hidden />
                          )}
                          {conf.label}
                        </span>
                      )}
                    </div>
                  )}
                </li>
              )
            })}
          </ul>

          {!running && (
            <section className="panel import__save">
              <div className="import__save-fields">
                <label className="field">
                  <span className="field__label">Tag everything with (optional)</span>
                  <input
                    className="input"
                    value={tag}
                    maxLength={40}
                    placeholder="imported"
                    onChange={(e) => setTag(e.target.value)}
                  />
                </label>
                <label className="field">
                  <span className="field__label">Add to a set (optional)</span>
                  <select
                    className="select"
                    value={listTarget}
                    onChange={(e) => setListTarget(e.target.value)}
                  >
                    <option value="">No set</option>
                    <option value="__new">New set…</option>
                    {lists.map((l) => (
                      <option key={l.id} value={l.id}>
                        {l.name}
                      </option>
                    ))}
                  </select>
                </label>
                {listTarget === '__new' && (
                  <label className="field">
                    <span className="field__label">New set name</span>
                    <input
                      className="input"
                      value={newListName}
                      maxLength={80}
                      onChange={(e) => setNewListName(e.target.value)}
                    />
                  </label>
                )}
              </div>
              <div className="import__bar">
                <Link className="btn btn--ghost" to="/library">
                  Go to library
                </Link>
                <button
                  type="button"
                  className="btn btn--primary"
                  disabled={
                    !chosen.length || saving || (listTarget === '__new' && !newListName.trim())
                  }
                  onClick={() => void saveAll()}
                >
                  {saving
                    ? 'Saving'
                    : `Save ${chosen.length} ${chosen.length === 1 ? label.one.toLowerCase() : label.many.toLowerCase()}`}
                </button>
              </div>
            </section>
          )}
        </>
      )}
    </Page>
  )
}
