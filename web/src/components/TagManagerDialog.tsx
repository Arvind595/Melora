import { Check, Pencil, Trash2, X } from 'lucide-react'
import { useState } from 'react'
import { deleteTag, normalizeTag, renameTag } from '../lib/collection'
import { plural } from '../lib/format'
import { Dialog } from './Dialog'
import { useToast } from '../context/toast'

interface Props {
  open: boolean
  onClose: () => void
  /** [tag, count] pairs, most used first. */
  tags: Array<[string, number]>
}

/** Rename, merge (rename onto an existing tag) or delete tags across the library. */
export function TagManagerDialog({ open, onClose, tags }: Props) {
  const toast = useToast()
  const [editing, setEditing] = useState<string | null>(null)
  const [draft, setDraft] = useState('')
  const [confirming, setConfirming] = useState<string | null>(null)

  const saveRename = async (from: string) => {
    const to = normalizeTag(draft)
    setEditing(null)
    if (!to || to === from) return
    const merged = tags.some(([t]) => t === to)
    const n = await renameTag(from, to)
    toast({
      message: merged
        ? `Merged “${from}” into “${to}”`
        : `Renamed “${from}” to “${to}” on ${plural(n, 'item')}`,
    })
  }

  return (
    <Dialog
      open={open}
      onClose={onClose}
      title="Manage tags"
      size="sm"
      description={<p className="muted">Rename a tag to an existing name to merge the two.</p>}
    >
      {tags.length === 0 ? (
        <p className="muted">
          No tags yet. Add them on any saved item, or select items in the library and choose Tag.
        </p>
      ) : (
        <ul className="tag-manager">
          {tags.map(([tag, count]) => (
            <li key={tag} className="tag-manager__row">
              {editing === tag ? (
                <form
                  className="tag-manager__edit"
                  onSubmit={(e) => {
                    e.preventDefault()
                    void saveRename(tag)
                  }}
                >
                  <input
                    className="input"
                    aria-label={`New name for ${tag}`}
                    value={draft}
                    ref={(el) => el?.focus()}
                    maxLength={40}
                    onChange={(e) => setDraft(e.target.value)}
                    onKeyDown={(e) => e.key === 'Escape' && (e.preventDefault(), setEditing(null))}
                  />
                  <button type="submit" className="btn btn--icon btn--sm" aria-label="Save name">
                    <Check size={14} aria-hidden />
                  </button>
                  <button
                    type="button"
                    className="btn btn--icon btn--ghost btn--sm"
                    aria-label="Cancel"
                    onClick={() => setEditing(null)}
                  >
                    <X size={14} aria-hidden />
                  </button>
                </form>
              ) : confirming === tag ? (
                <div className="tag-manager__confirm">
                  <span>
                    Remove “{tag}” from {plural(count, 'item')}?
                  </span>
                  <button
                    type="button"
                    className="btn btn--sm btn--danger-solid"
                    onClick={async () => {
                      setConfirming(null)
                      await deleteTag(tag)
                      toast({ message: `Deleted tag “${tag}”` })
                    }}
                  >
                    Delete
                  </button>
                  <button
                    type="button"
                    className="btn btn--sm btn--ghost"
                    onClick={() => setConfirming(null)}
                  >
                    Cancel
                  </button>
                </div>
              ) : (
                <>
                  <span className="chip chip--tag tag-manager__name">{tag}</span>
                  <span className="muted small tabular">{plural(count, 'item')}</span>
                  <span className="tag-manager__actions">
                    <button
                      type="button"
                      className="btn btn--icon btn--ghost btn--sm"
                      aria-label={`Rename ${tag}`}
                      onClick={() => {
                        setEditing(tag)
                        setDraft(tag)
                      }}
                    >
                      <Pencil size={14} aria-hidden />
                    </button>
                    <button
                      type="button"
                      className="btn btn--icon btn--ghost btn--sm"
                      aria-label={`Delete ${tag}`}
                      onClick={() => setConfirming(tag)}
                    >
                      <Trash2 size={14} aria-hidden />
                    </button>
                  </span>
                </>
              )}
            </li>
          ))}
        </ul>
      )}
    </Dialog>
  )
}
