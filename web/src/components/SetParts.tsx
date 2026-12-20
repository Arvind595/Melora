import { Cover } from './Cover'
import { Sleeve } from './Sleeve'
import { useItemsByKeys } from '../hooks/useLibrary'
import { itemCoverSource } from '../lib/coverart'
import { GROUP_SUGGESTIONS } from '../lib/sets'
import type { MusicList } from '../lib/types'

/** Four covers from the set, or a sleeve in the set's colour when it has fewer. */
export function SetMosaic({ list }: { list: MusicList }) {
  const items = useItemsByKeys(list.itemKeys.slice(0, 4))
  if (items.length < 4) {
    return (
      <div className="mosaic mosaic--single">
        {items[0] ? (
          <Cover source={itemCoverSource(items[0])} title={items[0].title} />
        ) : (
          <Sleeve seed={list.id} title={list.name} />
        )}
      </div>
    )
  }
  return (
    <div className="mosaic">
      {items.map((item) => (
        <Cover key={item.key} source={itemCoverSource(item)} title={item.title} />
      ))}
    </div>
  )
}

export function GroupInput({
  value,
  onChange,
  groups,
}: {
  value: string
  onChange: (v: string) => void
  groups: string[]
}) {
  const options = [...new Set([...groups.filter(Boolean), ...GROUP_SUGGESTIONS])]
  return (
    <label className="field">
      <span className="field__label">Group (optional)</span>
      <input
        className="input"
        list="set-groups"
        value={value}
        maxLength={40}
        placeholder="Mood, Activity, Language…"
        onChange={(e) => onChange(e.target.value)}
      />
      <datalist id="set-groups">
        {options.map((g) => (
          <option key={g} value={g} />
        ))}
      </datalist>
    </label>
  )
}
