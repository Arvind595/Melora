import { act, type ReactNode } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { MemoryRouter, Route, Routes } from 'react-router'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import { ActionsContext, type Actions } from '../context/actions'
import { fetchJson } from '../lib/http'
import { bohemianStudio, queenArtist, queenDiscography, underPressure } from '../test/fixtures'
import { ArtistPage } from './ArtistPage'
import { SearchPage } from './SearchPage'

vi.mock('../lib/http', { spy: true })
vi.mock('../lib/cache', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../lib/cache')>()),
  cached: async (_key: string, _ttl: number, load: () => Promise<unknown>) => load(),
}))
vi.mock('../hooks/useLibrary', () => ({
  useItem: () => undefined,
  useItems: () => ({ items: [], loaded: true }),
}))

const actions: Actions = {
  savedKeys: new Set(),
  isSaved: () => false,
  toggleSave: vi.fn(),
  save: vi.fn(),
  remove: vi.fn(),
  openListPicker: vi.fn(),
  copy: vi.fn(),
}

let container: HTMLDivElement
let root: Root

beforeEach(() => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  container = document.createElement('div')
  document.body.append(container)
  root = createRoot(container)
})

afterEach(async () => {
  await act(async () => root.unmount())
  container.remove()
  vi.mocked(fetchJson).mockReset()
  vi.unstubAllGlobals()
})

async function renderPage(path: string, page: ReactNode, url = path) {
  await act(async () => {
    root.render(
      <ActionsContext.Provider value={actions}>
        <MemoryRouter initialEntries={[url]}>
          <Routes>
            <Route path={path} element={page} />
          </Routes>
        </MemoryRouter>
      </ActionsContext.Provider>,
    )
  })
}

async function clickButton(label: string) {
  const button = [...container.querySelectorAll('button')].find((b) =>
    b.textContent.trim().startsWith(label),
  )
  if (!button) throw new Error(`Button not found: ${label}`)
  await act(async () => button.click())
}

it('paginates the fallback search and clears an error when retry succeeds', async () => {
  let requestsForSecondPage = 0
  vi.mocked(fetchJson).mockImplementation(async (_, url) => {
    const { searchParams } = new URL(url)
    if (searchParams.has('dismax')) return { count: 0, recordings: [] }
    if (searchParams.get('offset') === '0') return { count: 2, recordings: [bohemianStudio] }
    if (++requestsForSecondPage === 1) throw new Error('Temporary search failure')
    return { count: 2, recordings: [underPressure] }
  })

  await renderPage('/search', <SearchPage />, '/search?q=example&type=songs')
  expect(container.textContent).toContain(bohemianStudio.title)
  await clickButton('Show more')
  expect(container.textContent).toContain('Temporary search failure')
  await clickButton('Try again')
  expect(container.textContent).toContain(underPressure.title)
  expect(container.textContent).not.toContain('Temporary search failure')
})

it('shows an empty discography when the artist has no releases', async () => {
  vi.mocked(fetchJson).mockImplementation(async (_, url) => {
    const { pathname } = new URL(url)
    if (pathname.endsWith('/release-group')) return { 'release-group-count': 0 }
    if (pathname.includes('/ws/2/artist/')) return { ...queenArtist, relations: [] }
    return []
  })

  await renderPage('/artist/:mbid', <ArtistPage />, `/artist/${queenArtist.id}`)
  expect(container.textContent).toContain('No releases on MusicBrainz yet.')
})

it('retries a failed discography page and keeps the releases already shown', async () => {
  const [first, second] = queenDiscography['release-groups']
  let requestsForSecondPage = 0
  vi.mocked(fetchJson).mockImplementation(async (_, url) => {
    const { pathname, searchParams } = new URL(url)
    if (pathname.endsWith('/release-group')) {
      if (searchParams.get('offset') === '0') {
        return { 'release-group-count': 2, 'release-groups': [first] }
      }
      if (++requestsForSecondPage === 1) throw new Error('Temporary discography failure')
      return { 'release-group-count': 2, 'release-groups': [second] }
    }
    if (pathname.includes('/ws/2/artist/')) return { ...queenArtist, relations: [] }
    return []
  })

  await renderPage('/artist/:mbid', <ArtistPage />, `/artist/${queenArtist.id}`)
  await clickButton('Load more releases')
  expect(container.textContent).toContain(first.title)
  expect(container.textContent).toContain('Temporary discography failure')
  await clickButton('Try again')
  expect(container.textContent).toContain(first.title)
  expect(container.textContent).toContain(second.title)
  expect(container.textContent).not.toContain('Temporary discography failure')
})
