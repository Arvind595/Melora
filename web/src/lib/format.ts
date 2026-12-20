/** Formatting helpers. All functions are pure and locale-aware where it matters. */

export function formatDuration(ms?: number | null): string {
  if (ms == null || !Number.isFinite(ms) || ms <= 0) return ''
  const total = Math.round(ms / 1000)
  const h = Math.floor(total / 3600)
  const m = Math.floor((total % 3600) / 60)
  const s = String(total % 60).padStart(2, '0')
  return h > 0 ? `${h}:${String(m).padStart(2, '0')}:${s}` : `${m}:${s}`
}

/** "1 hr 12 min" style total, used for album and list running times. */
export function formatTotalDuration(ms: number): string {
  if (!Number.isFinite(ms) || ms <= 0) return ''
  const minutes = Math.round(ms / 60000)
  if (minutes < 60) return `${minutes} min`
  const h = Math.floor(minutes / 60)
  const m = minutes % 60
  return m ? `${h} hr ${m} min` : `${h} hr`
}

export function yearOf(date?: string | null): number | undefined {
  if (typeof date !== 'string' || !date) return undefined
  const y = Number.parseInt(date.slice(0, 4), 10)
  return Number.isFinite(y) && y > 0 ? y : undefined
}

/** Formats a MusicBrainz partial date (YYYY, YYYY-MM or YYYY-MM-DD). */
export function formatDate(date?: string | null): string {
  if (typeof date !== 'string' || !date) return ''
  const [y, m, d] = date.split('-')
  if (!m) return y
  const dt = new Date(Date.UTC(Number(y), Number(m) - 1, d ? Number(d) : 1))
  if (Number.isNaN(dt.getTime())) return date
  return new Intl.DateTimeFormat(undefined, {
    year: 'numeric',
    month: 'short',
    ...(d ? { day: 'numeric' } : {}),
    timeZone: 'UTC',
  }).format(dt)
}

const RELATIVE_UNITS: Array<[Intl.RelativeTimeFormatUnit, number]> = [
  ['year', 365 * 24 * 3600 * 1000],
  ['month', 30 * 24 * 3600 * 1000],
  ['week', 7 * 24 * 3600 * 1000],
  ['day', 24 * 3600 * 1000],
  ['hour', 3600 * 1000],
  ['minute', 60 * 1000],
]

export function relativeTime(timestamp: number, now = Date.now()): string {
  const diff = timestamp - now
  const abs = Math.abs(diff)
  const rtf = new Intl.RelativeTimeFormat(undefined, { numeric: 'auto' })
  for (const [unit, size] of RELATIVE_UNITS) {
    if (abs >= size) return rtf.format(Math.round(diff / size), unit)
  }
  return 'just now'
}

export function countryName(code?: string | null): string | undefined {
  if (!code) return undefined
  if (code === 'XW') return 'Worldwide'
  if (code === 'XE') return 'Europe'
  try {
    return new Intl.DisplayNames(undefined, { type: 'region' }).of(code.toUpperCase()) ?? code
  } catch {
    return code
  }
}

export function formatNumber(n: number): string {
  return new Intl.NumberFormat().format(n)
}

export function formatCompact(n: number): string {
  return new Intl.NumberFormat(undefined, { notation: 'compact', maximumFractionDigits: 1 }).format(
    n,
  )
}

export function plural(n: number, one: string, many = `${one}s`): string {
  return `${formatNumber(n)} ${n === 1 ? one : many}`
}

export function formatBytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) return '0 B'
  const units = ['B', 'KB', 'MB', 'GB']
  const i = Math.min(units.length - 1, Math.floor(Math.log(bytes) / Math.log(1024)))
  return `${(bytes / 1024 ** i).toFixed(i === 0 ? 0 : 1)} ${units[i]}`
}

/** "Queen", "Queen & David Bowie", "3 artists" for long credits. */
export function shortList(names: string[], max = 2): string {
  if (names.length <= max) return names.join(' & ')
  return `${names.slice(0, max).join(', ')} +${names.length - max}`
}
