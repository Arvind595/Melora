import { createContext, useContext } from 'react'
import type { CollectionItem, MusicEntity } from '../lib/types'

export type Target = MusicEntity | CollectionItem

export interface Actions {
  /** Keys of every saved item, kept live. */
  savedKeys: Set<string>
  isSaved: (entity: Target) => boolean
  /** Saves, or removes with an Undo toast if already saved. */
  toggleSave: (entity: Target) => Promise<void>
  save: (entity: Target) => Promise<CollectionItem>
  remove: (keys: string[], label: string) => Promise<void>
  /** Opens the dialog for filing items into sets. */
  openListPicker: (targets: Target[]) => void
  copy: (text: string, what?: string) => Promise<void>
}

export const ActionsContext = createContext<Actions | null>(null)

export function useActions(): Actions {
  const ctx = useContext(ActionsContext)
  if (!ctx) throw new Error('useActions must be used inside <ActionsProvider>')
  return ctx
}
