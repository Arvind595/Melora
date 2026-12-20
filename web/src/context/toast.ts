import { createContext, useContext } from 'react'

export interface ToastOptions {
  message: string
  action?: { label: string; onClick: () => void }
  tone?: 'default' | 'error'
  /** Milliseconds; 0 keeps it until dismissed. */
  duration?: number
}

export const ToastContext = createContext<(options: ToastOptions) => void>(() => {})

/** Shows a short message at the bottom of the screen, optionally with an action such as Undo. */
export function useToast(): (options: ToastOptions) => void {
  return useContext(ToastContext)
}
