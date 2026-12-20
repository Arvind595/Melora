import { androidBridge, saveAndroidFile } from './android'

/** Small browser helpers. */

export async function downloadText(filename: string, text: string, mime = 'text/plain'): Promise<boolean> {
  if (androidBridge) return saveAndroidFile(filename, text, mime)
  const blob = new Blob([text], { type: `${mime};charset=utf-8` })
  const url = URL.createObjectURL(blob)
  const a = document.createElement('a')
  a.href = url
  a.download = filename
  document.body.appendChild(a)
  a.click()
  a.remove()
  setTimeout(() => URL.revokeObjectURL(url), 1000)
  return true
}

/** Copies text, falling back to execCommand where the Clipboard API is blocked (plain http). */
export async function copyText(text: string): Promise<boolean> {
  if (androidBridge) return androidBridge.copyText(text)
  try {
    if (navigator.clipboard && window.isSecureContext) {
      await navigator.clipboard.writeText(text)
      return true
    }
  } catch {
    // fall through
  }
  try {
    const area = document.createElement('textarea')
    area.value = text
    area.setAttribute('readonly', '')
    area.style.position = 'fixed'
    area.style.opacity = '0'
    document.body.appendChild(area)
    area.select()
    const ok = document.execCommand('copy')
    area.remove()
    return ok
  } catch {
    return false
  }
}

export function isWebUrl(url: string): boolean {
  return /^https?:\/\//i.test(url)
}

/** Props for opening a link: web pages in a new tab, app URIs (spotify:) in place. */
export function linkProps(url: string): { href: string; target?: string; rel?: string } {
  return isWebUrl(url) ? { href: url, target: '_blank', rel: 'noopener noreferrer' } : { href: url }
}

export const isMac =
  typeof navigator !== 'undefined' &&
  /Mac|iPhone|iPad/.test(navigator.platform || navigator.userAgent)

export function modKey(): string {
  return isMac ? '⌘' : 'Ctrl'
}

/** True when the keyboard event started in a text field. */
export function isTyping(event: KeyboardEvent): boolean {
  const el = event.target as HTMLElement | null
  if (!el) return false
  const tag = el.tagName
  return tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || el.isContentEditable
}

export function readFileText(file: File): Promise<string> {
  return file.text()
}

export const GLOBAL_SEARCH_ID = 'global-search'

/** Focuses the search box in the top bar and selects its text. */
export function focusGlobalSearch(): void {
  const input = document.getElementById(GLOBAL_SEARCH_ID) as HTMLInputElement | null
  input?.focus()
  input?.select()
}
