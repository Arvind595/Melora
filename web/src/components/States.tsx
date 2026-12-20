import { LoaderCircle, RotateCcw, TriangleAlert } from 'lucide-react'
import type { ReactNode } from 'react'

export function Spinner({ label = 'Loading' }: { label?: string }) {
  return (
    <span className="spinner" role="status">
      <LoaderCircle size={18} aria-hidden />
      <span className="visually-hidden">{label}</span>
    </span>
  )
}

export function EmptyState({
  title,
  children,
  actions,
  art,
}: {
  title: string
  children?: ReactNode
  actions?: ReactNode
  art?: ReactNode
}) {
  return (
    <div className="empty">
      {art && <div className="empty__art">{art}</div>}
      <h2 className="empty__title">{title}</h2>
      {children && <div className="empty__body">{children}</div>}
      {actions && <div className="empty__actions">{actions}</div>}
    </div>
  )
}

export function ErrorState({ message, onRetry }: { message: string; onRetry?: () => void }) {
  return (
    <div className="error-state" role="alert">
      <TriangleAlert size={20} aria-hidden />
      <span>{message}</span>
      {onRetry && (
        <button type="button" className="btn btn--sm" onClick={onRetry}>
          <RotateCcw size={14} aria-hidden />
          Try again
        </button>
      )}
    </div>
  )
}

export function RowSkeletons({ count = 6 }: { count?: number }) {
  return (
    <ul className="song-list" aria-hidden="true">
      {Array.from({ length: count }, (_, i) => (
        <li key={i} className="song-row song-row--skeleton">
          <span className="skeleton skeleton--cover" />
          <span className="song-row__main">
            <span
              className="skeleton skeleton--line"
              style={{ width: `${55 + ((i * 17) % 30)}%` }}
            />
            <span
              className="skeleton skeleton--line skeleton--thin"
              style={{ width: `${30 + ((i * 11) % 25)}%` }}
            />
          </span>
        </li>
      ))}
    </ul>
  )
}

export function CardSkeletons({ count = 6, round }: { count?: number; round?: boolean }) {
  return (
    <ul className={`card-grid${round ? ' card-grid--artists' : ''}`} aria-hidden="true">
      {Array.from({ length: count }, (_, i) => (
        <li key={i} className="card card--skeleton">
          <span className={`skeleton skeleton--art${round ? ' skeleton--round' : ''}`} />
          <span className="skeleton skeleton--line" style={{ width: '70%' }} />
          <span className="skeleton skeleton--line skeleton--thin" style={{ width: '45%' }} />
        </li>
      ))}
    </ul>
  )
}

export function SectionHead({
  title,
  children,
  id,
}: {
  title: ReactNode
  children?: ReactNode
  id?: string
}) {
  return (
    <div className="section-head">
      <h2 className="section-head__title" id={id}>
        {title}
      </h2>
      {children && <div className="section-head__extra">{children}</div>}
    </div>
  )
}
