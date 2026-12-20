import { ChevronLeft, ChevronRight } from 'lucide-react'
import {
  useCallback,
  useEffect,
  useId,
  useLayoutEffect,
  useRef,
  useState,
  type KeyboardEvent as ReactKeyboardEvent,
  type ReactNode,
  type RefObject,
} from 'react'
import { createPortal } from 'react-dom'
import { linkProps } from '../lib/dom'

export interface MenuItem {
  id: string
  label: string
  icon?: ReactNode
  hint?: ReactNode
  /** External or app link; opened like a normal link. */
  href?: string
  onSelect?: () => void
  /** Opens a nested list in place of the current one. */
  submenu?: MenuItem[]
  submenuTitle?: string
  danger?: boolean
  disabled?: boolean
}

export interface MenuSection {
  title?: string
  items: MenuItem[]
}

interface TriggerProps {
  ref: RefObject<HTMLButtonElement | null>
  onClick: () => void
  'aria-haspopup': 'menu'
  'aria-expanded': boolean
  'aria-controls': string | undefined
}

interface MenuProps {
  label: string
  sections: MenuSection[] | (() => MenuSection[])
  renderTrigger: (props: TriggerProps) => ReactNode
  align?: 'start' | 'end'
}

const SHEET_QUERY = '(max-width: 719px)'

/**
 * Accessible dropdown menu. Arrow keys move between items, Escape closes and
 * returns focus. On phones it opens as a bottom sheet.
 */
export function Menu({ label, sections, renderTrigger, align = 'end' }: MenuProps) {
  const [open, setOpen] = useState(false)
  const [stack, setStack] = useState<Array<{ title: string; items: MenuItem[] }>>([])
  const triggerRef = useRef<HTMLButtonElement | null>(null)
  const panelRef = useRef<HTMLDivElement | null>(null)
  const [position, setPosition] = useState<{ top: number; left: number } | null>(null)
  const [sheet, setSheet] = useState(false)
  const id = useId()

  const close = useCallback((restoreFocus = true) => {
    setOpen(false)
    setStack([])
    if (restoreFocus) triggerRef.current?.focus()
  }, [])

  const place = useCallback(() => {
    const trigger = triggerRef.current
    const panel = panelRef.current
    if (!trigger || !panel) return
    const isSheet = window.matchMedia(SHEET_QUERY).matches
    setSheet(isSheet)
    if (isSheet) {
      setPosition(null)
      return
    }
    const r = trigger.getBoundingClientRect()
    const w = panel.offsetWidth
    const h = panel.offsetHeight
    const margin = 8
    let left = align === 'end' ? r.right - w : r.left
    left = Math.max(margin, Math.min(left, window.innerWidth - w - margin))
    let top = r.bottom + 6
    if (top + h > window.innerHeight - margin && r.top - h - 6 > margin) top = r.top - h - 6
    top = Math.max(margin, Math.min(top, window.innerHeight - h - margin))
    setPosition({ top, left })
  }, [align])

  useLayoutEffect(() => {
    // Positioning needs the rendered size of the panel, so it is measured here.
    // oxlint-disable-next-line react/set-state-in-effect
    if (open) place()
  }, [open, stack, place])

  useEffect(() => {
    if (!open) return
    const onPointer = (event: PointerEvent) => {
      const target = event.target as Node
      if (panelRef.current?.contains(target) || triggerRef.current?.contains(target)) return
      close(false)
    }
    const onReflow = () => place()
    document.addEventListener('pointerdown', onPointer)
    window.addEventListener('resize', onReflow)
    window.addEventListener('scroll', onReflow, true)
    return () => {
      document.removeEventListener('pointerdown', onPointer)
      window.removeEventListener('resize', onReflow)
      window.removeEventListener('scroll', onReflow, true)
    }
  }, [open, close, place])

  useEffect(() => {
    if (!open) return
    const first = panelRef.current?.querySelector<HTMLElement>(
      '[role="menuitem"]:not([aria-disabled="true"])',
    )
    first?.focus({ preventScroll: true })
  }, [open, stack])

  const resolved = open ? (typeof sections === 'function' ? sections() : sections) : []
  const current = stack.at(-1)
  const visible: MenuSection[] = current
    ? [{ title: current.title, items: current.items }]
    : resolved

  const onKeyDown = (event: ReactKeyboardEvent<HTMLDivElement>) => {
    const items = Array.from(
      panelRef.current?.querySelectorAll<HTMLElement>(
        '[role="menuitem"]:not([aria-disabled="true"])',
      ) ?? [],
    )
    const index = items.indexOf(document.activeElement as HTMLElement)
    if (event.key === 'ArrowDown') {
      event.preventDefault()
      items[(index + 1) % items.length]?.focus()
    } else if (event.key === 'ArrowUp') {
      event.preventDefault()
      items[(index - 1 + items.length) % items.length]?.focus()
    } else if (event.key === 'Home') {
      event.preventDefault()
      items[0]?.focus()
    } else if (event.key === 'End') {
      event.preventDefault()
      items.at(-1)?.focus()
    } else if (event.key === 'Escape') {
      event.preventDefault()
      if (stack.length) setStack((s) => s.slice(0, -1))
      else close()
    } else if (event.key === 'ArrowLeft' && stack.length) {
      event.preventDefault()
      setStack((s) => s.slice(0, -1))
    } else if (event.key === 'Tab') {
      close(false)
    }
  }

  const activate = (item: MenuItem) => {
    if (item.disabled) return
    if (item.submenu) {
      setStack((s) => [...s, { title: item.submenuTitle ?? item.label, items: item.submenu ?? [] }])
      return
    }
    item.onSelect?.()
    close(!item.href)
  }

  return (
    <>
      {renderTrigger({
        ref: triggerRef,
        onClick: () => (open ? close() : setOpen(true)),
        'aria-haspopup': 'menu',
        'aria-expanded': open,
        'aria-controls': open ? id : undefined,
      })}
      {open &&
        createPortal(
          <>
            {sheet && (
              // Tapping outside the sheet closes it; Escape does the same from the keyboard.
              // oxlint-disable-next-line jsx-a11y/click-events-have-key-events, jsx-a11y/no-static-element-interactions
              <div className="menu-backdrop" aria-hidden="true" onClick={() => close(false)} />
            )}
            <div
              ref={panelRef}
              id={id}
              role="menu"
              aria-label={current?.title ?? label}
              className={`menu${sheet ? ' menu--sheet' : ''}`}
              style={
                position
                  ? { top: position.top, left: position.left }
                  : sheet
                    ? undefined
                    : { visibility: 'hidden' }
              }
              onKeyDown={onKeyDown}
            >
              {current && (
                <button
                  type="button"
                  role="menuitem"
                  className="menu__item menu__back"
                  onClick={() => setStack((s) => s.slice(0, -1))}
                >
                  <ChevronLeft size={16} aria-hidden />
                  <span>Back</span>
                </button>
              )}
              {visible.map((section, i) => (
                <div
                  className="menu__section"
                  key={section.title ?? i}
                  role="group"
                  aria-label={section.title}
                >
                  {section.title && <div className="menu__title">{section.title}</div>}
                  {section.items.map((item) => {
                    const content = (
                      <>
                        {item.icon && <span className="menu__icon">{item.icon}</span>}
                        <span className="menu__label">{item.label}</span>
                        {item.hint && <span className="menu__hint">{item.hint}</span>}
                        {item.submenu && (
                          <ChevronRight size={16} className="menu__chev" aria-hidden />
                        )}
                      </>
                    )
                    const className = `menu__item${item.danger ? ' menu__item--danger' : ''}`
                    if (item.href && !item.disabled) {
                      return (
                        <a
                          key={item.id}
                          role="menuitem"
                          className={className}
                          href={item.href}
                          target={linkProps(item.href).target}
                          rel={linkProps(item.href).rel}
                          onClick={() => activate(item)}
                        >
                          {content}
                        </a>
                      )
                    }
                    return (
                      <button
                        key={item.id}
                        type="button"
                        role="menuitem"
                        className={className}
                        aria-disabled={item.disabled || undefined}
                        onClick={() => activate(item)}
                      >
                        {content}
                      </button>
                    )
                  })}
                </div>
              ))}
            </div>
          </>,
          document.body,
        )}
    </>
  )
}
