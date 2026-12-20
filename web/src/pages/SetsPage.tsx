import { Plus, Sparkles } from 'lucide-react'
import { useState } from 'react'
import { Link, useNavigate } from 'react-router'
import { Dialog } from '../components/Dialog'
import { GroupInput, SetMosaic } from '../components/SetParts'
import { Page, PageHeader } from '../components/Page'
import { groupSets } from '../lib/sets'
import { Sleeve } from '../components/Sleeve'
import { EmptyState, SectionHead } from '../components/States'
import { useToast } from '../context/toast'
import { useLists } from '../hooks/useLibrary'
import { MOOD_PRESETS, createList, createPresetSets } from '../lib/collection'
import { plural, relativeTime } from '../lib/format'
import { playSaveSound } from '../lib/sound'

function NewSetDialog({
  open,
  onClose,
  groups,
}: {
  open: boolean
  onClose: () => void
  groups: string[]
}) {
  const navigate = useNavigate()
  const [name, setName] = useState('')
  const [group, setGroup] = useState('')
  const [description, setDescription] = useState('')
  const submit = async () => {
    if (!name.trim()) return
    const list = await createList(name, description, [], group)
    playSaveSound()
    setName('')
    setGroup('')
    setDescription('')
    onClose()
    navigate(`/sets/${list.id}`)
  }
  return (
    <Dialog
      open={open}
      onClose={onClose}
      title="New set"
      size="sm"
      footer={
        <>
          <button type="button" className="btn btn--ghost" onClick={onClose}>
            Cancel
          </button>
          <button
            type="submit"
            form="new-set-form"
            className="btn btn--primary"
            disabled={!name.trim()}
          >
            Create set
          </button>
        </>
      }
    >
      <form
        id="new-set-form"
        className="stack"
        onSubmit={(e) => {
          e.preventDefault()
          void submit()
        }}
      >
        <label className="field">
          <span className="field__label">Name</span>
          <input
            className="input"
            value={name}
            maxLength={80}
            data-autofocus
            placeholder="Late-night drive"
            onChange={(e) => setName(e.target.value)}
          />
        </label>
        <GroupInput value={group} onChange={setGroup} groups={groups} />
        <label className="field">
          <span className="field__label">Description (optional)</span>
          <textarea
            className="textarea"
            rows={3}
            value={description}
            maxLength={500}
            onChange={(e) => setDescription(e.target.value)}
          />
        </label>
      </form>
    </Dialog>
  )
}

export function SetsPage() {
  const { lists, loaded } = useLists()
  const toast = useToast()
  const [creating, setCreating] = useState(false)
  const grouped = groupSets(lists)
  const groups = grouped.map((g) => g.group)
  const hasMood = lists.some((l) => (l.group ?? '').toLowerCase() === 'mood')

  const addMoods = async () => {
    const n = await createPresetSets(MOOD_PRESETS, 'Mood')
    if (n) playSaveSound()
    toast({ message: n ? `Added ${plural(n, 'mood set')}` : 'You already have these mood sets' })
  }

  return (
    <Page title="Sets" className="sets">
      <PageHeader
        title="Sets"
        actions={
          <button type="button" className="btn btn--primary" onClick={() => setCreating(true)}>
            <Plus size={16} aria-hidden />
            New set
          </button>
        }
      >
        <p>
          Your own categories: moods, activities, languages or playlists. Put a song, album or
          artist in as many sets as you like, then export a set as a playlist, a page of links or a
          backup.
        </p>
      </PageHeader>

      {loaded && !hasMood && (
        <aside className="preset-strip">
          <div className="preset-strip__sleeves" aria-hidden="true">
            {MOOD_PRESETS.slice(0, 4).map((m) => (
              <Sleeve key={m} seed={`mood-${m}`} title={m} />
            ))}
          </div>
          <div className="preset-strip__text">
            <h2>Start with mood sets</h2>
            <p className="muted">
              {MOOD_PRESETS.join(', ')}. You can rename or delete any of them.
            </p>
          </div>
          <button type="button" className="btn" onClick={() => void addMoods()}>
            <Sparkles size={16} aria-hidden />
            Add mood sets
          </button>
        </aside>
      )}

      {loaded && lists.length === 0 ? (
        <EmptyState
          title="No sets yet"
          actions={
            <button type="button" className="btn btn--primary" onClick={() => setCreating(true)}>
              <Plus size={16} aria-hidden />
              Create a set
            </button>
          }
        >
          <p>
            You can also file music into sets from any item&rsquo;s page or menu, or select several
            items in your library.
          </p>
        </EmptyState>
      ) : (
        grouped.map(({ group, sets }) => (
          <section key={group || 'ungrouped'} aria-label={group || 'Other sets'}>
            {(group || grouped.length > 1) && (
              <SectionHead title={group || 'Other sets'}>
                <span className="muted small">{plural(sets.length, 'set')}</span>
              </SectionHead>
            )}
            <ul className="card-grid card-grid--sets">
              {sets.map((list) => (
                <li
                  key={list.id}
                  className="card set-card"
                  style={{ ['--set-color' as string]: list.color }}
                >
                  <SetMosaic list={list} />
                  <div className="card__text">
                    <Link className="card__title stretched" to={`/sets/${list.id}`}>
                      {list.name}
                    </Link>
                    <span className="card__meta">
                      <span>{plural(list.itemKeys.length, 'item')}</span>
                      <span>{relativeTime(list.updatedAt)}</span>
                    </span>
                  </div>
                </li>
              ))}
            </ul>
          </section>
        ))
      )}
      <NewSetDialog open={creating} onClose={() => setCreating(false)} groups={groups} />
    </Page>
  )
}
