import { useCallback, useEffect, useEffectEvent, useState } from 'react'
import { errorMessage, isAbortError } from '../lib/http'

export interface AsyncState<T> {
  data: T | undefined
  error: string | undefined
  loading: boolean
  retry: () => void
}

/**
 * Runs `load` whenever `key` changes (null = idle). The previous request is
 * aborted, so fast navigation never shows stale data.
 */
export function useAsync<T>(
  key: string | null,
  load: (signal: AbortSignal) => Promise<T>,
): AsyncState<T> {
  const run = useEffectEvent((signal: AbortSignal) => load(signal))
  const [attempt, setAttempt] = useState(0)
  const fullKey = key === null ? null : `${key}#${attempt}`
  const [state, setState] = useState<{ key: string | null; data?: T; error?: string }>({
    key: null,
  })

  useEffect(() => {
    if (fullKey === null) return
    const controller = new AbortController()
    run(controller.signal)
      .then((data) => {
        if (!controller.signal.aborted) setState({ key: fullKey, data })
      })
      .catch((error: unknown) => {
        if (controller.signal.aborted || isAbortError(error)) return
        setState({ key: fullKey, error: errorMessage(error) })
      })
    return () => controller.abort()
  }, [fullKey])

  const retry = useCallback(() => setAttempt((n) => n + 1), [])
  const current = fullKey !== null && state.key === fullKey
  return {
    data: current ? state.data : undefined,
    error: current ? state.error : undefined,
    loading: fullKey !== null && !current,
    retry,
  }
}
