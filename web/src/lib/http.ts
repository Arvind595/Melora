/** Rate-limited, abortable JSON fetching with retries. */

export class HttpError extends Error {
  readonly status: number

  constructor(status: number, message: string) {
    super(message)
    this.name = 'HttpError'
    this.status = status
  }
}

export function isAbortError(error: unknown): boolean {
  return (
    typeof error === 'object' &&
    error !== null &&
    'name' in error &&
    (error as { name: unknown }).name === 'AbortError'
  )
}

function abortReason(signal: AbortSignal): unknown {
  return signal.reason ?? new DOMException('The request was aborted.', 'AbortError')
}

interface Job {
  start: () => void
  cancel: () => void
  priority: number
  seq: number
}

export interface ScheduleOptions {
  signal?: AbortSignal
  /** Higher runs first. Background work uses negative priorities. */
  priority?: number
}

/**
 * Starts at most one task per `interval` milliseconds. Queued tasks can be
 * cancelled with an AbortSignal and are then dropped without using a slot.
 */
export class RequestQueue {
  private jobs: Job[] = []
  private lastStart = -Infinity
  private timer: ReturnType<typeof setTimeout> | undefined
  private seq = 0
  private readonly interval: number
  private readonly listeners = new Set<(pending: number) => void>()

  constructor(interval: number) {
    this.interval = interval
  }

  get pending(): number {
    return this.jobs.length
  }

  schedule<T>(task: () => Promise<T>, options: ScheduleOptions = {}): Promise<T> {
    const { signal, priority = 0 } = options
    return new Promise<T>((resolve, reject) => {
      if (signal?.aborted) {
        reject(abortReason(signal))
        return
      }
      const onAbort = () => {
        const index = this.jobs.indexOf(job)
        if (index >= 0) {
          this.jobs.splice(index, 1)
          this.emit()
          reject(abortReason(signal as AbortSignal))
        }
      }
      const job: Job = {
        priority,
        seq: this.seq++,
        start: () => {
          signal?.removeEventListener('abort', onAbort)
          task().then(resolve, reject)
        },
        cancel: () => signal?.removeEventListener('abort', onAbort),
      }
      signal?.addEventListener('abort', onAbort, { once: true })
      this.jobs.push(job)
      this.jobs.sort((a, b) => b.priority - a.priority || a.seq - b.seq)
      this.emit()
      this.pump()
    })
  }

  /** Delays the next start, e.g. after the server reported it was busy. */
  backoff(ms: number): void {
    this.lastStart = Math.max(this.lastStart, Date.now() + ms - this.interval)
    if (this.timer !== undefined) {
      clearTimeout(this.timer)
      this.timer = undefined
    }
    this.pump()
  }

  subscribe(listener: (pending: number) => void): () => void {
    this.listeners.add(listener)
    return () => this.listeners.delete(listener)
  }

  private pump(): void {
    if (this.timer !== undefined || this.jobs.length === 0) return
    const wait = Math.max(0, this.lastStart + this.interval - Date.now())
    this.timer = setTimeout(() => {
      this.timer = undefined
      const job = this.jobs.shift()
      if (job) {
        this.lastStart = Date.now()
        this.emit()
        job.start()
      }
      this.pump()
    }, wait)
  }

  private emit(): void {
    for (const listener of this.listeners) listener(this.jobs.length)
  }
}

export interface FetchJsonOptions extends ScheduleOptions {
  retries?: number
  /** First retry delay; doubles each attempt. */
  retryDelay?: number
}

/**
 * Fetches JSON through a queue. Busy responses (429/5xx) and network errors
 * are retried with exponential backoff; 4xx errors are thrown immediately.
 */
export async function fetchJson<T>(
  queue: RequestQueue,
  url: string,
  options: FetchJsonOptions = {},
): Promise<T> {
  const { signal, priority = 0, retries = 2, retryDelay = 1500 } = options
  for (let attempt = 0; ; attempt++) {
    try {
      return await queue.schedule(
        async () => {
          const response = await fetch(url, { signal })
          if (!response.ok) {
            throw new HttpError(response.status, describeStatus(response.status))
          }
          return (await response.json()) as T
        },
        { signal, priority: priority + attempt },
      )
    } catch (error) {
      if (isAbortError(error) || signal?.aborted) throw error
      const retryable =
        error instanceof HttpError
          ? error.status === 429 || error.status >= 500
          : error instanceof TypeError
      if (!retryable || attempt >= retries) throw error
      queue.backoff(retryDelay * 2 ** attempt)
    }
  }
}

function describeStatus(status: number): string {
  if (status === 404) return 'Not found'
  if (status === 400) return 'The search could not be understood'
  if (status === 429 || status === 503) return 'The music database is busy. Please try again.'
  if (status >= 500) return 'The music database had a problem. Please try again.'
  return `Request failed (${status})`
}

export function errorMessage(error: unknown): string {
  if (error instanceof HttpError) return error.message
  if (error instanceof TypeError)
    return 'Could not reach the music database. Check your connection.'
  if (error instanceof Error) return error.message
  return 'Something went wrong.'
}
