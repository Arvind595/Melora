import '@fontsource-variable/archivo/wdth.css'
import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { registerSW } from 'virtual:pwa-register'
import App from './App.tsx'
import { pruneCache } from './lib/cache'
import { installAndroidLinks } from './lib/android'
import { getSettings } from './lib/settings'
import { prepareSound } from './lib/sound'
import './styles/index.css'

installAndroidLinks(() => getSettings().preferDesktopApp)
document.addEventListener('click', prepareSound, { capture: true })

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
)

// Offline support: caches the app shell so it opens without a connection.
registerSW({ immediate: true })

// Housekeeping that can wait until the app is idle.
const idle = window.requestIdleCallback ?? ((cb: () => void) => setTimeout(cb, 1500))
idle(() => void pruneCache())
