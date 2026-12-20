import { RouterProvider, createHashRouter } from 'react-router'
import { AppShell } from './components/AppShell'
import { ToastProvider } from './components/Toast'
import { ActionsProvider } from './context/ActionsContext'
import { HomePage } from './pages/HomePage'
import { LibraryPage } from './pages/LibraryPage'
import { NotFoundPage, RouteError } from './pages/NotFoundPage'
import { SearchPage } from './pages/SearchPage'

// Hash routes (#/library) work on any static host, including GitHub Pages,
// without server rewrites.
const router = createHashRouter([
  {
    path: '/',
    element: (
      <ActionsProvider>
        <AppShell />
      </ActionsProvider>
    ),
    errorElement: <RouteError />,
    // Shown only while a lazily loaded page is fetched on first load.
    hydrateFallbackElement: <div className="boot" aria-busy="true" />,
    children: [
      { index: true, element: <HomePage /> },
      { path: 'search', element: <SearchPage /> },
      { path: 'library', element: <LibraryPage /> },
      // Less-visited pages load on demand (and are precached for offline use).
      {
        path: 'sets',
        lazy: () => import('./pages/SetsPage').then((m) => ({ Component: m.SetsPage })),
      },
      {
        path: 'sets/:id',
        lazy: () => import('./pages/SetDetailPage').then((m) => ({ Component: m.SetDetailPage })),
      },
      {
        path: 'song/:mbid',
        lazy: () => import('./pages/SongPage').then((m) => ({ Component: m.SongPage })),
      },
      {
        path: 'album/:mbid',
        lazy: () => import('./pages/AlbumPage').then((m) => ({ Component: m.AlbumPage })),
      },
      {
        path: 'artist/:mbid',
        lazy: () => import('./pages/ArtistPage').then((m) => ({ Component: m.ArtistPage })),
      },
      {
        path: 'import',
        lazy: () => import('./pages/ImportPage').then((m) => ({ Component: m.ImportPage })),
      },
      {
        path: 'settings',
        lazy: () => import('./pages/SettingsPage').then((m) => ({ Component: m.SettingsPage })),
      },
      { path: '*', element: <NotFoundPage /> },
    ],
  },
])

export default function App() {
  return (
    <ToastProvider>
      <RouterProvider router={router} />
    </ToastProvider>
  )
}
