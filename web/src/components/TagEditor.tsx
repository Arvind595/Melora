import { X } from 'lucide-react'
import { useId, useMemo, useState } from 'react'
import { normalizeTag } from '../lib/collection'

interface TagEditorProps {
  tags: string[]
  /** Called with new tags only, so quick successive entries never overwrite each other. */
  onAdd: (tags: string[]) => void
  onRemove: (tag: string) => void
  /** Existing tags across the library, offered as suggestions. */
  suggestions?: string[]
  label?: string
}

export function TagEditor({
  tags,
  onAdd,
  onRemove,
  suggestions = [],
  label = 'Tags',
}: TagEditorProps) {
  const [draft, setDraft] = useState('')
  const listId = useId()
  const inputId = useId()

  const options = useMemo(
    () => suggestions.filter((s) => !tags.includes(s)).slice(0, 50),
    [suggestions, tags],
  )

  const add = (value: string) => {
    const parts = value
      .split(',')
      .map(normalizeTag)
      .filter((t) => t && !tags.includes(t))
    setDraft('')
    if (parts.length) onAdd([...new Set(parts)])
  }

  return (
    <div className="tag-editor">
      <label className="field__label" htmlFor={inputId}>
        {label}
      </label>
      <div className="tag-editor__box">
        {tags.map((tag) => (
          <span key={tag} className="chip chip--tag">
            {tag}
            <button
              type="button"
              className="chip__remove"
              aria-label={`Remove tag ${tag}`}
              onClick={() => onRemove(tag)}
            >
              <X size={12} aria-hidden />
            </button>
          </span>
        ))}
        <input
          id={inputId}
          className="tag-editor__input"
          list={listId}
          value={draft}
          placeholder={tags.length ? 'Add another' : 'Add a tag, e.g. road trip'}
          maxLength={40}
          onChange={(e) => {
            const v = e.target.value
            if (v.endsWith(',')) add(v)
            else setDraft(v)
          }}
          onKeyDown={(e) => {
            if (e.key === 'Enter') {
              e.preventDefault()
              add(draft)
            } else if (e.key === 'Backspace' && !draft && tags.length) {
              onRemove(tags[tags.length - 1])
            }
          }}
          onBlur={() => add(draft)}
        />
        <datalist id={listId}>
          {options.map((o) => (
            <option key={o} value={o} />
          ))}
        </datalist>
      </div>
    </div>
  )
}
