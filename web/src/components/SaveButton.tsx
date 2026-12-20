import { Heart } from 'lucide-react'
import { useState } from 'react'
import { useActions } from '../context/actions'
import type { CollectionItem, MusicEntity } from '../lib/types'

interface Props {
  entity: MusicEntity | CollectionItem
  variant?: 'icon' | 'label' | 'overlay'
}

/** Heart toggle. Pink always means "in your library". */
export function SaveButton({ entity, variant = 'icon' }: Props) {
  const { isSaved, toggleSave } = useActions()
  const saved = isSaved(entity)
  const [pop, setPop] = useState(false)
  const label = saved
    ? `Remove “${entity.title}” from your library`
    : `Save “${entity.title}” to your library`

  return (
    <button
      type="button"
      className={`save-btn save-btn--${variant}${saved ? ' is-saved' : ''}${pop ? ' is-popping' : ''}`}
      aria-pressed={saved}
      aria-label={variant === 'label' ? undefined : label}
      title={variant === 'label' ? undefined : saved ? 'Saved' : 'Save'}
      onClick={(event) => {
        event.preventDefault()
        event.stopPropagation()
        if (!saved) setPop(true)
        void toggleSave(entity)
      }}
      onAnimationEnd={() => setPop(false)}
    >
      <Heart
        size={variant === 'label' ? 18 : 20}
        fill={saved ? 'currentColor' : 'none'}
        aria-hidden
      />
      {variant === 'label' && <span>{saved ? 'Saved' : 'Save'}</span>}
    </button>
  )
}
