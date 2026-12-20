import { X } from 'lucide-react'
import { useCallback, useMemo, useRef, useState, type ReactNode } from 'react'
import { ToastContext, type ToastOptions } from '../context/toast'

interface ToastEntry extends ToastOptions {
  id: number
}

export function ToastProvider({ children }: { children: ReactNode }) {
  const [toasts, setToasts] = useState<ToastEntry[]>([])
  const nextId = useRef(1)
  const timers = useRef(new Map<number, ReturnType<typeof setTimeout>>())

  const dismiss = useCallback((id: number) => {
    setToasts((list) => list.filter((t) => t.id !== id))
    const timer = timers.current.get(id)
    if (timer) clearTimeout(timer)
    timers.current.delete(id)
  }, [])

  const schedule = useCallback(
    (id: number, duration: number) => {
      if (duration <= 0) return
      timers.current.set(
        id,
        setTimeout(() => dismiss(id), duration),
      )
    },
    [dismiss],
  )

  const show = useCallback(
    (options: ToastOptions) => {
      const id = nextId.current++
      const entry: ToastEntry = { duration: options.action ? 6000 : 3500, ...options, id }
      setToasts((list) => [...list.slice(-2), entry])
      schedule(id, entry.duration ?? 0)
    },
    [schedule],
  )

  const pause = (id: number) => {
    const timer = timers.current.get(id)
    if (timer) clearTimeout(timer)
  }

  const value = useMemo(() => show, [show])

  return (
    <ToastContext.Provider value={value}>
      {children}
      <section className="toaster" aria-label="Notifications">
        <div aria-live="polite" aria-atomic="false" className="toaster__stack">
          {toasts.map((t) => (
            <div
              key={t.id}
              className={`toast${t.tone === 'error' ? ' toast--error' : ''}`}
              onPointerEnter={() => pause(t.id)}
              onPointerLeave={() => schedule(t.id, 2500)}
            >
              <span className="toast__message">{t.message}</span>
              {t.action && (
                <button
                  type="button"
                  className="toast__action"
                  onClick={() => {
                    t.action?.onClick()
                    dismiss(t.id)
                  }}
                >
                  {t.action.label}
                </button>
              )}
              <button
                type="button"
                className="toast__close"
                aria-label="Dismiss"
                onClick={() => dismiss(t.id)}
              >
                <X size={16} />
              </button>
            </div>
          ))}
        </div>
      </section>
    </ToastContext.Provider>
  )
}
