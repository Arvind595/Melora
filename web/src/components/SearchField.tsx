import { History, Search, X } from 'lucide-react'
import { useEffect, useRef, useState } from 'react'
import { useLocation, useNavigate, useSearchParams } from 'react-router'
import { GLOBAL_SEARCH_ID as INPUT_ID, focusGlobalSearch, modKey } from '../lib/dom'
import { rememberSearch, updateSettings, useSettings } from '../lib/settings'

/**
 * The search box in the top bar. Typing shows results as you go; the query
 * lives in the URL so results can be bookmarked and the back button works.
 */
export function SearchField() {
  const navigate = useNavigate()
  const location = useLocation()
  const [params] = useSearchParams()
  const onSearchPage = location.pathname === '/search'
  const urlQuery = onSearchPage ? (params.get('q') ?? '') : ''
  const [text, setText] = useState(urlQuery)
  const [focused, setFocused] = useState(false)
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined)
  const { recentSearches } = useSettings()

  // Follow the URL when it changes from outside (back/forward, suggestion chips).
  const lastUrlQuery = useRef(urlQuery)
  useEffect(() => {
    if (urlQuery !== lastUrlQuery.current) {
      lastUrlQuery.current = urlQuery
      setText(urlQuery)
    }
  }, [urlQuery])

  useEffect(() => () => clearTimeout(timer.current), [])

  const go = (value: string, immediate = false) => {
    clearTimeout(timer.current)
    const run = () => {
      const q = value.trim()
      const type = onSearchPage ? (params.get('type') ?? 'all') : 'all'
      const search = new URLSearchParams()
      if (q) search.set('q', q)
      if (type !== 'all') search.set('type', type)
      lastUrlQuery.current = q
      navigate({ pathname: '/search', search: search.toString() }, { replace: onSearchPage })
    }
    if (immediate) run()
    else timer.current = setTimeout(run, 320)
  }

  const showRecent = focused && !text && recentSearches.length > 0

  return (
    <form
      className="search-field"
      role="search"
      onSubmit={(e) => {
        e.preventDefault()
        go(text, true)
        rememberSearch(text)
      }}
    >
      <Search size={18} className="search-field__icon" aria-hidden />
      <label htmlFor={INPUT_ID} className="visually-hidden">
        Search songs, albums and artists
      </label>
      <input
        id={INPUT_ID}
        className="search-field__input"
        type="search"
        autoComplete="off"
        spellCheck={false}
        enterKeyHint="search"
        placeholder="Search songs, albums and artists"
        value={text}
        onChange={(e) => {
          setText(e.target.value)
          if (e.target.value.trim() || onSearchPage) go(e.target.value)
        }}
        onFocus={() => setFocused(true)}
        onBlur={() => setTimeout(() => setFocused(false), 150)}
        onKeyDown={(e) => {
          if (e.key === 'Escape') {
            if (text) {
              e.preventDefault()
              setText('')
              if (onSearchPage) go('', true)
            } else {
              e.currentTarget.blur()
            }
          }
        }}
      />
      {text ? (
        <button
          type="button"
          className="search-field__clear"
          aria-label="Clear search"
          onClick={() => {
            setText('')
            if (onSearchPage) go('', true)
            focusGlobalSearch()
          }}
        >
          <X size={16} aria-hidden />
        </button>
      ) : (
        <kbd className="search-field__kbd" aria-hidden>
          {modKey() === '⌘' ? '⌘K' : '/'}
        </kbd>
      )}
      {showRecent && (
        <div className="recent-pop" role="group" aria-label="Recent searches">
          <div className="recent-pop__head">
            <span>Recent searches</span>
            <button
              type="button"
              className="link-btn"
              onMouseDown={(e) => e.preventDefault()}
              onClick={() => updateSettings({ recentSearches: [] })}
            >
              Clear
            </button>
          </div>
          {recentSearches.slice(0, 8).map((q) => (
            <button
              key={q}
              type="button"
              className="recent-pop__item"
              onMouseDown={(e) => e.preventDefault()}
              onClick={() => {
                setText(q)
                go(q, true)
              }}
            >
              <History size={16} aria-hidden />
              {q}
            </button>
          ))}
        </div>
      )}
    </form>
  )
}
