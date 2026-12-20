import { useLiveQuery } from 'dexie-react-hooks'
import { useCallback, useMemo, useState, type ReactNode } from 'react'
import { SetPickerDialog } from '../components/SetPickerDialog'
import { ActionsContext, type Actions, type Target } from './actions'
import { useToast } from './toast'
import { enrichItem, removeItems, restoreSnapshot, saveEntity } from '../lib/collection'
import { requestPersistentStorage } from '../lib/db'
import { db } from '../lib/db'
import { copyText } from '../lib/dom'
import { getSettings } from '../lib/settings'
import { playSaveSound } from '../lib/sound'
import { itemKey } from '../lib/types'

/** Keys of every saved version of an entity (search results may merge several recordings). */
function candidateKeys(entity: Target): string[] {
  const ids =
    entity.type === 'recording' && 'versionIds' in entity && entity.versionIds?.length
      ? entity.versionIds
      : [entity.mbid]
  return ids.map((id) => itemKey(entity.type, id))
}

const EMPTY = new Set<string>()
let askedPersistence = false

export function ActionsProvider({ children }: { children: ReactNode }) {
  const toast = useToast()
  const keys = useLiveQuery(
    async () => new Set((await db.items.toCollection().primaryKeys()) as string[]),
    [],
  )
  const savedKeys = keys ?? EMPTY
  const [pickerTargets, setPickerTargets] = useState<Target[] | null>(null)

  const isSaved = useCallback(
    (entity: Target) => candidateKeys(entity).some((k) => savedKeys.has(k)),
    [savedKeys],
  )

  const save = useCallback(async (entity: Target) => {
    const item = await saveEntity(entity)
    if (!askedPersistence) {
      // Ask once, at the first save, so the browser keeps the collection safe.
      askedPersistence = true
      void requestPersistentStorage()
    }
    const settings = getSettings()
    if (settings.enrichOnSave && !item.enrichedAt) {
      enrichItem(item.key, settings.wikiLang).catch(() => {
        // Enrichment is a bonus; the item is already saved.
      })
    }
    return item
  }, [])

  const remove = useCallback(
    async (removeKeys: string[], label: string) => {
      if (!removeKeys.length) return
      const snapshot = await removeItems(removeKeys)
      toast({
        message: `Removed ${label}`,
        action: { label: 'Undo', onClick: () => void restoreSnapshot(snapshot) },
      })
    },
    [toast],
  )

  const openListPicker = useCallback((targets: Target[]) => setPickerTargets(targets), [])

  const toggleSave = useCallback(
    async (entity: Target) => {
      const present = candidateKeys(entity).filter((k) => savedKeys.has(k))
      try {
        if (present.length) {
          await remove(present, `“${entity.title}”`)
        } else {
          await save(entity)
          playSaveSound()
          toast({
            message: `Saved “${entity.title}”`,
            action: { label: 'Add to set', onClick: () => setPickerTargets([entity]) },
          })
        }
      } catch {
        toast({
          message: 'Could not update your library. Storage may be full or blocked.',
          tone: 'error',
        })
      }
    },
    [savedKeys, remove, save, toast],
  )

  const copy = useCallback(
    async (text: string, what = 'Copied') => {
      const ok = await copyText(text)
      toast(
        ok ? { message: what } : { message: 'Copying is blocked in this browser.', tone: 'error' },
      )
    },
    [toast],
  )

  const value = useMemo<Actions>(
    () => ({ savedKeys, isSaved, toggleSave, save, remove, openListPicker, copy }),
    [savedKeys, isSaved, toggleSave, save, remove, openListPicker, copy],
  )

  return (
    <ActionsContext.Provider value={value}>
      {children}
      <SetPickerDialog
        open={pickerTargets !== null}
        targets={pickerTargets ?? []}
        savedKeys={savedKeys}
        onClose={() => setPickerTargets(null)}
      />
    </ActionsContext.Provider>
  )
}
