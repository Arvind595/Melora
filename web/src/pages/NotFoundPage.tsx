import { Link, isRouteErrorResponse, useRouteError } from 'react-router'
import { Page } from '../components/Page'
import { EmptyState } from '../components/States'

export function NotFoundPage() {
  return (
    <Page title="Not found">
      <EmptyState
        title="This page doesn’t exist"
        actions={
          <Link className="btn btn--primary" to="/">
            Go home
          </Link>
        }
      >
        <p>The link may be mistyped, or the page has moved.</p>
      </EmptyState>
    </Page>
  )
}

export function RouteError() {
  const error = useRouteError()
  const message = isRouteErrorResponse(error)
    ? `${error.status} ${error.statusText}`
    : error instanceof Error
      ? error.message
      : 'Unknown error'
  return (
    <div className="page">
      <EmptyState
        title="Something broke on this page"
        actions={
          <>
            <button
              type="button"
              className="btn btn--primary"
              onClick={() => window.location.reload()}
            >
              Reload
            </button>
            <a className="btn" href="#/">
              Go home
            </a>
          </>
        }
      >
        <p>Your saved music is safe. The error was: {message}</p>
      </EmptyState>
    </div>
  )
}
