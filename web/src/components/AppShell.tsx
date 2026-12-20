import { FileUp, House, Layers, Library, Search, Settings } from 'lucide-react'
import { useEffect, useRef, useState } from 'react'
import { NavLink, Outlet, ScrollRestoration, useLocation, useNavigate } from 'react-router'
import { useItems, useLists } from '../hooks/useLibrary'
import { focusGlobalSearch, isTyping } from '../lib/dom'
import { useSettings } from '../lib/settings'
import { androidBridge } from '../lib/android'
import { Logo } from './Logo'
import { SearchField } from './SearchField'
import { ShortcutsDialog } from './ShortcutsDialog'

const NAV = [
  { to: '/', label: 'Home', icon: House, end: true },
  { to: '/search', label: 'Search', icon: Search },
  { to: '/library', label: 'Library', icon: Library },
  { to: '/sets', label: 'Sets', icon: Layers },
  { to: '/import', label: 'Import', icon: FileUp },
  { to: '/settings', label: 'Settings', icon: Settings },
] as const

const TABBAR = NAV.filter((n) => n.to !== '/import')

function useThemeAttributes() {
  const { theme, accent } = useSettings()
  useEffect(() => {
    const root = document.documentElement
    const media = window.matchMedia('(prefers-color-scheme: dark)')
    const apply = () => {
      const resolved = theme === 'system' ? (media.matches ? 'dark' : 'light') : theme
      root.dataset.theme = resolved
      root.dataset.accent = accent
      androidBridge?.theme(resolved === 'dark')
      document
        .querySelector('meta[name="theme-color"]')
        ?.setAttribute('content', resolved === 'dark' ? '#111017' : '#f2eff4')
    }
    apply()
    media.addEventListener('change', apply)
    return () => media.removeEventListener('change', apply)
  }, [theme, accent])
}

function useGlobalShortcuts(openHelp: () => void) {
  const navigate = useNavigate()
  const pendingG = useRef(0)
  useEffect(() => {
    const routes: Record<string, string> = {
      h: '/',
      s: '/search',
      l: '/library',
      t: '/sets',
      i: '/import',
      ',': '/settings',
    }
    const onKey = (event: KeyboardEvent) => {
      if (event.defaultPrevented) return
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 'k') {
        event.preventDefault()
        focusGlobalSearch()
        return
      }
      if (isTyping(event) || event.metaKey || event.ctrlKey || event.altKey) return
      if (event.key === '/') {
        event.preventDefault()
        focusGlobalSearch()
      } else if (event.key === '?') {
        event.preventDefault()
        openHelp()
      } else if (event.key === 'g') {
        pendingG.current = Date.now()
      } else if (Date.now() - pendingG.current < 1200 && routes[event.key]) {
        event.preventDefault()
        pendingG.current = 0
        navigate(routes[event.key])
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [navigate, openHelp])
}

export function AppShell() {
  const { items } = useItems()
  const { lists } = useLists()
  const [helpOpen, setHelpOpen] = useState(false)
  const location = useLocation()
  const mainRef = useRef<HTMLElement>(null)
  useThemeAttributes()
  useGlobalShortcuts(() => setHelpOpen(true))

  // Move focus to the page on navigation so screen readers announce it.
  const firstRender = useRef(true)
  useEffect(() => {
    if (firstRender.current) {
      firstRender.current = false
      return
    }
    if (location.pathname !== '/search') mainRef.current?.focus({ preventScroll: true })
  }, [location.pathname])

  const counts: Record<string, number | undefined> = {
    '/library': items.length,
    '/sets': lists.length,
  }

  return (
    <div className="shell">
      <a className="skip-link" href="#main">
        Skip to content
      </a>
      <aside className="sidebar" aria-label="Main">
        <NavLink to="/" className="brand" aria-label="Melora home">
          <Logo />
          <span className="brand__word">Melora</span>
        </NavLink>
        <nav className="nav" aria-label="Main">
          {NAV.map(({ to, label, icon: Icon, ...rest }) => (
            <NavLink key={to} to={to} end={'end' in rest} className="nav__link">
              <Icon size={20} aria-hidden />
              <span className="nav__label">{label}</span>
              {counts[to] ? <span className="nav__count tabular">{counts[to]}</span> : null}
            </NavLink>
          ))}
        </nav>
        {lists.length > 0 && (
          <div className="sidebar__lists">
            <p className="sidebar__heading">Your sets</p>
            <ul>
              {lists.slice(0, 8).map((list) => (
                <li key={list.id}>
                  <NavLink to={`/sets/${list.id}`} className="sidebar__list">
                    <span
                      className="sidebar__swatch"
                      style={{ background: list.color }}
                      aria-hidden
                    />
                    <span className="sidebar__list-name">{list.name}</span>
                  </NavLink>
                </li>
              ))}
            </ul>
          </div>
        )}
      </aside>

      <div className="main">
        <header className="topbar">
          <NavLink to="/" className="topbar__brand" aria-label="Melora home">
            <Logo />
          </NavLink>
          <SearchField />
          <button className="topbar__shortcut btn btn--ghost" type="button" onClick={() => setHelpOpen(true)} title="Keyboard shortcuts" aria-label="Keyboard shortcuts">?</button>
        </header>
        <main id="main" ref={mainRef} tabIndex={-1} className="main__content">
          <Outlet />
        </main>
      </div>

      <nav className="tabbar" aria-label="Main">
        {TABBAR.map(({ to, label, icon: Icon, ...rest }) => (
          <NavLink key={to} to={to} end={'end' in rest} className="tabbar__link">
            <Icon size={22} aria-hidden />
            <span>{label}</span>
          </NavLink>
        ))}
      </nav>

      <ShortcutsDialog open={helpOpen} onClose={() => setHelpOpen(false)} />
      <ScrollRestoration />
    </div>
  )
}
