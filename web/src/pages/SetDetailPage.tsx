import {
  ArrowDown,
  ArrowUp,
  GripVertical,
  Library,
  ListX,
  Pencil,
  Share,
  Trash2,
  X,
} from 'lucide-react'
import { useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router'
import { Dialog } from '../components/Dialog'
import { EntityRow } from '../components/EntityRow'
import { ExportDialog } from '../components/ExportDialog'
import { SongList } from '../components/Items'
import { Page } from '../components/Page'
import { EmptyState } from '../components/States'
import { useToast } from '../context/toast'
import { useItemsByKeys, useList, useLists } from '../hooks/useLibrary'
import {
  LIST_COLORS,
  deleteList,
  moveInList,
  removeFromList,
  restoreList,
  restoreSnapshot,
  updateList,
} from '../lib/collection'
import { formatTotalDuration, plural } from '../lib/format'
import type { MusicList } from '../lib/types'
import { GroupInput, SetMosaic } from '../components/SetParts'

function EditSetDialog({
  list,
  open,
  onClose,
}: {
  list: MusicList
  open: boolean
  onClose: () => void
}) {
  const { lists } = useLists()
  const [name, setName] = useState(list.name)
  const [group, setGroup] = useState(list.group ?? '')
  const [description, setDescription] = useState(list.description)
  const [color, setColor] = useState(list.color)
  return (
    <Dialog
      open={open}
      onClose={onClose}
      title="Edit set"
      size="sm"
      footer={
        <>
          <button type="button" className="btn btn--ghost" onClick={onClose}>
            Cancel
          </button>
          <button
            type="button"
            className="btn btn--primary"
            disabled={!name.trim()}
            onClick={() => {
              void updateList(list.id, {
                name: name.trim(),
                group,
                description: description.trim(),
                color,
              })
              onClose()
            }}
          >
            Save changes
          </button>
        </>
      }
    >
      <div className="stack">
        <label className="field">
          <span className="field__label">Name</span>
          <input
            className="input"
            value={name}
            maxLength={80}
            onChange={(e) => setName(e.target.value)}
          />
        </label>
        <GroupInput value={group} onChange={setGroup} groups={lists.map((l) => l.group ?? '')} />
        <label className="field">
          <span className="field__label">Description</span>
          <textarea
            className="textarea"
            rows={3}
            value={description}
            maxLength={500}
            onChange={(e) => setDescription(e.target.value)}
          />
        </label>
        <fieldset className="field">
          <legend className="field__label">Colour</legend>
          <div className="swatches">
            {LIST_COLORS.map((c) => (
              <label key={c} className="swatch" style={{ background: c }}>
                <input
                  type="radio"
                  name="set-color"
                  value={c}
                  checked={color === c}
                  onChange={() => setColor(c)}
                />
                <span className="visually-hidden">{c}</span>
              </label>
            ))}
          </div>
        </fieldset>
      </div>
    </Dialog>
  )
}

export function SetDetailPage() {
  const { id } = useParams()
  const navigate = useNavigate()
  const toast = useToast()
  const { list, loaded } = useList(id)
  const items = useItemsByKeys(list?.itemKeys ?? [])
  const [editing, setEditing] = useState(false)
  const [exporting, setExporting] = useState(false)
  const [reordering, setReordering] = useState(false)
  const [dragIndex, setDragIndex] = useState<number | null>(null)

  if (!loaded) return <Page title="Set">{null}</Page>
  if (!list) {
    return (
      <Page title="Set not found">
        <EmptyState
          title="This set doesn’t exist"
          actions={
            <Link className="btn" to="/sets">
              Back to sets
            </Link>
          }
        >
          <p>It may have been deleted, or the link came from another device.</p>
        </EmptyState>
      </Page>
    )
  }

  // Keep the set's own order; skip keys whose item was removed from the library.
  const byKey = new Map(items.map((i) => [i.key, i]))
  const ordered = list.itemKeys.map((k) => byKey.get(k)).filter((i) => i !== undefined)
  const songMs = ordered.reduce(
    (sum, i) => sum + (i.type === 'recording' ? (i.lengthMs ?? 0) : 0),
    0,
  )

  const onDelete = async () => {
    const removed = await deleteList(list.id)
    navigate('/sets')
    if (removed) {
      toast({
        message: `Deleted “${removed.name}”`,
        action: { label: 'Undo', onClick: () => void restoreList(removed) },
      })
    }
  }

  return (
    <Page title={list.name} className="set-detail">
      <header
        className="entity-head entity-head--set"
        style={{ ['--set-color' as string]: list.color }}
      >
        <div className="entity-head__art">
          <SetMosaic list={list} />
        </div>
        <div className="entity-head__text">
          <p className="entity-head__kind">{list.group ? `${list.group} set` : 'Set'}</p>
          <h1 className="entity-head__title display">{list.name}</h1>
          {list.description && <p className="entity-head__sub">{list.description}</p>}
          <div className="entity-head__meta">
            <span>{plural(ordered.length, 'item')}</span>
            {songMs > 0 && <span>{formatTotalDuration(songMs)} of songs</span>}
          </div>
          <div className="entity-head__actions">
            <button
              type="button"
              className="btn btn--primary"
              disabled={!ordered.length}
              onClick={() => setExporting(true)}
            >
              <Share size={16} aria-hidden />
              Export
            </button>
            <button type="button" className="btn" onClick={() => setEditing(true)}>
              <Pencil size={16} aria-hidden />
              Edit
            </button>
            <button
              type="button"
              className={`btn${reordering ? ' is-active' : ''}`}
              aria-pressed={reordering}
              disabled={ordered.length < 2}
              onClick={() => setReordering((r) => !r)}
            >
              {reordering ? <X size={16} aria-hidden /> : <GripVertical size={16} aria-hidden />}
              {reordering ? 'Done' : 'Reorder'}
            </button>
            <button
              type="button"
              className="btn btn--ghost btn--danger"
              onClick={() => void onDelete()}
            >
              <Trash2 size={16} aria-hidden />
              Delete
            </button>
          </div>
        </div>
      </header>

      {ordered.length === 0 ? (
        <EmptyState
          title="This set is empty"
          actions={
            <Link className="btn btn--primary" to="/library">
              <Library size={16} aria-hidden />
              Pick from your library
            </Link>
          }
        >
          <p>
            Open any saved item and tap this set under “Sets”, or select several items in your
            library and choose “Add to set”.
          </p>
        </EmptyState>
      ) : (
        <SongList label={`Items in ${list.name}`}>
          {ordered.map((item, index) => (
            <EntityRow
              key={item.key}
              entity={item}
              leading={
                reordering ? (
                  <span
                    className={`reorder${dragIndex === index ? ' is-dragging' : ''}`}
                    draggable
                    onDragStart={(e) => {
                      setDragIndex(index)
                      e.dataTransfer.effectAllowed = 'move'
                    }}
                    onDragEnd={() => setDragIndex(null)}
                    onDragOver={(e) => e.preventDefault()}
                    onDrop={(e) => {
                      e.preventDefault()
                      if (dragIndex !== null && dragIndex !== index)
                        void moveInList(list.id, dragIndex, index)
                      setDragIndex(null)
                    }}
                  >
                    <GripVertical size={16} aria-hidden className="reorder__grip" />
                    <button
                      type="button"
                      className="btn btn--icon btn--ghost btn--sm"
                      aria-label={`Move “${item.title}” up`}
                      disabled={index === 0}
                      onClick={() => void moveInList(list.id, index, index - 1)}
                    >
                      <ArrowUp size={14} aria-hidden />
                    </button>
                    <button
                      type="button"
                      className="btn btn--icon btn--ghost btn--sm"
                      aria-label={`Move “${item.title}” down`}
                      disabled={index === ordered.length - 1}
                      onClick={() => void moveInList(list.id, index, index + 1)}
                    >
                      <ArrowDown size={14} aria-hidden />
                    </button>
                  </span>
                ) : undefined
              }
              menuExtra={{
                items: [
                  {
                    id: 'remove-from-set',
                    label: 'Remove from this set',
                    icon: <ListX size={16} />,
                    onSelect: async () => {
                      const snapshot = await removeFromList(list.id, [item.key])
                      if (!snapshot) return
                      toast({
                        message: `Removed “${item.title}” from “${list.name}”`,
                        action: { label: 'Undo', onClick: () => void restoreSnapshot(snapshot) },
                      })
                    },
                  },
                ],
              }}
            />
          ))}
        </SongList>
      )}
      {editing && <EditSetDialog list={list} open={editing} onClose={() => setEditing(false)} />}
      <ExportDialog
        open={exporting}
        onClose={() => setExporting(false)}
        name={list.name}
        description={list.description}
        items={ordered}
        list={list}
      />
    </Page>
  )
}
