import { Check, Plus } from 'lucide-react'
import { useMemo, useState } from 'react'
import { useLists } from '../hooks/useLibrary'
import { addToList, createList, enrichItem, removeFromList, saveEntities } from '../lib/collection'
import { plural } from '../lib/format'
import { getSettings } from '../lib/settings'
import { groupSets, isSavedItem, targetKey } from '../lib/sets'
import type { CollectionItem, MusicEntity, MusicList } from '../lib/types'
import { Dialog } from './Dialog'
import { useToast } from '../context/toast'

type Target = MusicEntity | CollectionItem

interface Props {
  open: boolean
  targets: Target[]
  savedKeys: Set<string>
  onClose: () => void
}

/**
 * Put items into your own sets. Each row works like a checkbox: tap to add,
 * tap again to take it out. The dialog stays open so you can file one song
 * under several moods at once.
 */
export function SetPickerDialog({ open, targets, savedKeys, onClose }: Props) {
  const { lists } = useLists()
  const toast = useToast()
  const [name, setName] = useState('')
  const [busy, setBusy] = useState(false)
  const keys = useMemo(() => targets.map((t) => targetKey(t, savedKeys)), [targets, savedKeys])
  const grouped = useMemo(() => groupSets(lists), [lists])

  /** Saves any targets that are not in the library yet, so sets can hold them. */
  const ensureSaved = async (): Promise<string[]> => {
    const unsaved = targets.filter(
      (t, i) => !isSavedItem(t) && !savedKeys.has(keys[i]),
    ) as MusicEntity[]
    if (unsaved.length) {
      const fresh = await saveEntities(unsaved)
      const s = getSettings()
      if (s.enrichOnSave) for (const k of fresh) enrichItem(k, s.wikiLang).catch(() => {})
    }
    return keys
  }

  const toggle = async (list: MusicList) => {
    if (busy) return
    setBusy(true)
    try {
      const allIn = keys.every((k) => list.itemKeys.includes(k))
      if (allIn) {
        await removeFromList(list.id, keys)
        toast({ message: `Removed from “${list.name}”` })
      } else {
        const added = await addToList(list.id, await ensureSaved())
        toast({
          message: `Added ${added === 1 ? `“${targets[0]?.title}”` : plural(added, 'item')} to “${list.name}”`,
        })
      }
    } finally {
      setBusy(false)
    }
  }

  const create = async () => {
    if (!name.trim() || busy) return
    setBusy(true)
    try {
      const list = await createList(name, '', await ensureSaved())
      setName('')
      toast({ message: `Created “${list.name}”` })
    } finally {
      setBusy(false)
    }
  }

  return (
    <Dialog
      open={open}
      onClose={() => {
        setName('')
        onClose()
      }}
      title={
        targets.length > 1
          ? `Sets for ${plural(targets.length, 'item')}`
          : `Sets for “${targets[0]?.title ?? ''}”`
      }
      size="sm"
      footer={
        <button type="button" className="btn btn--primary" onClick={onClose}>
          Done
        </button>
      }
    >
      {grouped.length > 0 ? (
        <div className="set-picker">
          {grouped.map(({ group, sets }) => (
            <div
              key={group || 'ungrouped'}
              className="set-picker__group"
              role="group"
              aria-label={group || 'Other sets'}
            >
              {grouped.length > 1 && <p className="set-picker__label">{group || 'Other sets'}</p>}
              <ul>
                {sets.map((list) => {
                  const inSet = keys.length > 0 && keys.every((k) => list.itemKeys.includes(k))
                  return (
                    <li key={list.id}>
                      <button
                        type="button"
                        aria-pressed={inSet}
                        className={`set-picker__item${inSet ? ' is-on' : ''}`}
                        onClick={() => void toggle(list)}
                      >
                        <span
                          className="set-picker__check"
                          style={{ ['--set-color' as string]: list.color }}
                          aria-hidden
                        >
                          {inSet && <Check size={14} strokeWidth={3} />}
                        </span>
                        <span className="set-picker__name">{list.name}</span>
                        <span className="set-picker__count tabular">{list.itemKeys.length}</span>
                      </button>
                    </li>
                  )
                })}
              </ul>
            </div>
          ))}
        </div>
      ) : (
        <p className="muted">
          No sets yet. Name one below, or add the ready-made mood sets from the Sets page.
        </p>
      )}
      <form
        className="inline-form"
        onSubmit={(e) => {
          e.preventDefault()
          void create()
        }}
      >
        <label className="visually-hidden" htmlFor="new-set-name">
          New set name
        </label>
        <input
          id="new-set-name"
          className="input"
          placeholder="New set, e.g. Rainy day"
          value={name}
          maxLength={80}
          onChange={(e) => setName(e.target.value)}
        />
        <button type="submit" className="btn" disabled={!name.trim() || busy}>
          <Plus size={16} aria-hidden />
          Create
        </button>
      </form>
    </Dialog>
  )
}
