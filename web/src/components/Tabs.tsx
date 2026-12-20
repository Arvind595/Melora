import { useRef, type KeyboardEvent, type ReactNode } from 'react'

export interface TabItem<T extends string> {
  value: T
  label: ReactNode
  count?: number
}

interface TabsProps<T extends string> {
  items: TabItem<T>[]
  value: T
  onChange: (value: T) => void
  label: string
  className?: string
}

/** Segmented tabs with roving focus (arrow keys move between tabs). */
export function Tabs<T extends string>({
  items,
  value,
  onChange,
  label,
  className = '',
}: TabsProps<T>) {
  const ref = useRef<HTMLDivElement>(null)
  const onKeyDown = (event: KeyboardEvent) => {
    if (event.key !== 'ArrowRight' && event.key !== 'ArrowLeft') return
    event.preventDefault()
    const index = items.findIndex((i) => i.value === value)
    const next =
      items[(index + (event.key === 'ArrowRight' ? 1 : -1) + items.length) % items.length]
    onChange(next.value)
    requestAnimationFrame(() =>
      ref.current?.querySelector<HTMLElement>('[aria-selected="true"]')?.focus(),
    )
  }
  return (
    <div
      ref={ref}
      role="tablist"
      aria-label={label}
      className={`tabs ${className}`}
      onKeyDown={onKeyDown}
    >
      {items.map((item) => {
        const active = item.value === value
        return (
          <button
            key={item.value}
            type="button"
            role="tab"
            aria-selected={active}
            tabIndex={active ? 0 : -1}
            className={`tabs__tab${active ? ' is-active' : ''}`}
            onClick={() => onChange(item.value)}
          >
            {item.label}
            {item.count !== undefined && (
              <span className="tabs__count tabular">{item.count.toLocaleString()}</span>
            )}
          </button>
        )
      })}
    </div>
  )
}
