interface AndroidBridge {
  openLink(url: string, preferApp: boolean): void
  saveText(filename: string, text: string, mime: string, id: string): void
  copyText(text: string): boolean
  theme(dark: boolean): void
}

declare global {
  interface Window {
    MeloraAndroid?: AndroidBridge
    meloraExportResult?: (id: string, saved: boolean) => void
  }
}

export const androidBridge = typeof window === 'undefined' ? undefined : window.MeloraAndroid

const exportsInProgress = new Map<string, (saved: boolean) => void>()

export function saveAndroidFile(filename: string, text: string, mime: string): Promise<boolean> {
  if (!androidBridge) return Promise.resolve(false)
  const bridge = androidBridge
  return new Promise((resolve) => {
    const id = crypto.randomUUID()
    exportsInProgress.set(id, resolve)
    try {
      bridge.saveText(filename, text, mime, id)
    } catch {
      exportsInProgress.delete(id)
      resolve(false)
    }
  })
}

export function installAndroidLinks(preferApp: () => boolean): void {
  if (!androidBridge) return
  const bridge = androidBridge
  window.meloraExportResult = (id, saved) => {
    exportsInProgress.get(id)?.(saved)
    exportsInProgress.delete(id)
  }
  document.addEventListener('click', (event) => {
    const anchor = event.target instanceof Element ? event.target.closest('a[href]') : null
    if (!(anchor instanceof HTMLAnchorElement)) return
    const url = new URL(anchor.href, location.href)
    if (url.origin === location.origin) return
    if (!['https:', 'http:', 'spotify:'].includes(url.protocol)) return
    event.preventDefault()
    bridge.openLink(url.href, preferApp())
  }, true)
}
