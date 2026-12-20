import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { HttpError, RequestQueue, errorMessage, fetchJson, isAbortError } from './http'

describe('RequestQueue', () => {
  beforeEach(() => {
    vi.useFakeTimers()
    vi.setSystemTime(new Date('2026-12-03T10:00:00Z'))
  })
  afterEach(() => vi.useRealTimers())

  it('spaces task starts by the interval', async () => {
    const queue = new RequestQueue(1000)
    const starts: number[] = []
    const task = () => {
      starts.push(Date.now())
      return Promise.resolve(starts.length)
    }
    const all = Promise.all([queue.schedule(task), queue.schedule(task), queue.schedule(task)])
    await vi.advanceTimersByTimeAsync(2500)
    expect(await all).toEqual([1, 2, 3])
    const t0 = starts[0]
    expect(starts.map((t) => t - t0)).toEqual([0, 1000, 2000])
  })

  it('runs higher priority work first', async () => {
    const queue = new RequestQueue(100)
    const order: string[] = []
    const make = (name: string) => () => {
      order.push(name)
      return Promise.resolve(name)
    }
    const a = queue.schedule(make('low'), { priority: -1 })
    const b = queue.schedule(make('high'), { priority: 5 })
    await vi.advanceTimersByTimeAsync(300)
    await Promise.all([a, b])
    expect(order).toEqual(['high', 'low'])
  })

  it('drops queued tasks when their signal aborts', async () => {
    const queue = new RequestQueue(1000)
    const run = vi.fn(() => Promise.resolve('ran'))
    const first = queue.schedule(run)
    const controller = new AbortController()
    const second = queue.schedule(run, { signal: controller.signal })
    controller.abort()
    await expect(second).rejects.toSatisfy(isAbortError)
    await vi.advanceTimersByTimeAsync(3000)
    await first
    expect(run).toHaveBeenCalledTimes(1)
    expect(queue.pending).toBe(0)
  })
})

describe('fetchJson', () => {
  afterEach(() => vi.unstubAllGlobals())

  it('retries busy responses and then succeeds', async () => {
    const fetchMock = vi
      .fn()
      .mockResolvedValueOnce(new Response('busy', { status: 503 }))
      .mockResolvedValueOnce(new Response(JSON.stringify({ ok: true }), { status: 200 }))
    vi.stubGlobal('fetch', fetchMock)
    const result = await fetchJson<{ ok: boolean }>(new RequestQueue(1), 'https://x.test/a', {
      retryDelay: 5,
    })
    expect(result).toEqual({ ok: true })
    expect(fetchMock).toHaveBeenCalledTimes(2)
  })

  it('does not retry client errors', async () => {
    const fetchMock = vi.fn().mockResolvedValue(new Response('nope', { status: 404 }))
    vi.stubGlobal('fetch', fetchMock)
    const error = await fetchJson(new RequestQueue(1), 'https://x.test/b', { retryDelay: 5 }).catch(
      (e: unknown) => e,
    )
    expect(error).toBeInstanceOf(HttpError)
    expect((error as HttpError).status).toBe(404)
    expect(fetchMock).toHaveBeenCalledTimes(1)
  })

  it('gives up after the retry budget', async () => {
    const fetchMock = vi.fn().mockRejectedValue(new TypeError('Failed to fetch'))
    vi.stubGlobal('fetch', fetchMock)
    const error = await fetchJson(new RequestQueue(1), 'https://x.test/c', {
      retries: 2,
      retryDelay: 1,
    }).catch((e: unknown) => e)
    expect(fetchMock).toHaveBeenCalledTimes(3)
    expect(errorMessage(error)).toMatch(/Could not reach/)
  })
})
