import { Star } from 'lucide-react'
import { useState, type KeyboardEvent } from 'react'

interface StarsProps {
  value: number
  onChange?: (value: number) => void
  size?: number
  label?: string
}

/** 0–5 star rating. Click the current rating again to clear it. */
export function Stars({ value, onChange, size = 20, label = 'Rating' }: StarsProps) {
  const [hover, setHover] = useState(0)
  const shown = hover || value

  if (!onChange) {
    return (
      <span
        className="stars stars--static"
        role="img"
        aria-label={value ? `${value} out of 5 stars` : 'Not rated'}
      >
        {[1, 2, 3, 4, 5].map((n) => (
          <Star
            key={n}
            size={size}
            fill={n <= value ? 'currentColor' : 'none'}
            className={n <= value ? 'is-on' : ''}
            aria-hidden
          />
        ))}
      </span>
    )
  }

  const onKeyDown = (event: KeyboardEvent) => {
    if (event.key === 'ArrowRight' || event.key === 'ArrowUp') {
      event.preventDefault()
      onChange(Math.min(5, value + 1))
    } else if (event.key === 'ArrowLeft' || event.key === 'ArrowDown') {
      event.preventDefault()
      onChange(Math.max(0, value - 1))
    } else if (/^[0-5]$/.test(event.key)) {
      onChange(Number(event.key))
    }
  }

  return (
    <div
      className="stars"
      role="slider"
      tabIndex={0}
      aria-label={label}
      aria-valuemin={0}
      aria-valuemax={5}
      aria-valuenow={value}
      aria-valuetext={value ? `${value} out of 5 stars` : 'Not rated'}
      onKeyDown={onKeyDown}
      onPointerLeave={() => setHover(0)}
    >
      {[1, 2, 3, 4, 5].map((n) => (
        <button
          key={n}
          type="button"
          tabIndex={-1}
          className={`stars__star${n <= shown ? ' is-on' : ''}`}
          aria-label={`${n} star${n > 1 ? 's' : ''}`}
          onPointerEnter={() => setHover(n)}
          onClick={() => onChange(n === value ? 0 : n)}
        >
          <Star size={size} fill={n <= shown ? 'currentColor' : 'none'} aria-hidden />
        </button>
      ))}
    </div>
  )
}
