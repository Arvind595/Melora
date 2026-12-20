import type { ReactNode } from 'react'
import { useDocumentTitle } from '../hooks/misc'

export function Page({
  title,
  children,
  className = '',
  docTitle,
}: {
  title?: string
  children: ReactNode
  className?: string
  docTitle?: string
}) {
  useDocumentTitle(docTitle ?? title)
  return <div className={`page ${className}`}>{children}</div>
}

export function PageHeader({
  title,
  children,
  actions,
}: {
  title: string
  children?: ReactNode
  actions?: ReactNode
}) {
  return (
    <header className="page-head">
      <div className="page-head__text">
        <h1 className="page-head__title display">{title}</h1>
        {children && <div className="page-head__desc">{children}</div>}
      </div>
      {actions && <div className="page-head__actions">{actions}</div>}
    </header>
  )
}
