import { modKey } from '../lib/dom'
import { Dialog } from './Dialog'

const SHORTCUTS: Array<[string[], string]> = [
  [['/'], 'Search'],
  [[modKey(), 'K'], 'Search from anywhere, even while typing'],
  [['g', 'h'], 'Go to Home'],
  [['g', 's'], 'Go to Search'],
  [['g', 'l'], 'Go to Library'],
  [['g', 't'], 'Go to Sets'],
  [['g', 'i'], 'Go to Import'],
  [['g', ','], 'Go to Settings'],
  [['Esc'], 'Clear the search or close a menu'],
  [['?'], 'Show this list'],
]

export function ShortcutsDialog({ open, onClose }: { open: boolean; onClose: () => void }) {
  return (
    <Dialog open={open} onClose={onClose} title="Keyboard shortcuts" size="sm">
      <dl className="shortcuts">
        {SHORTCUTS.map(([keys, action]) => (
          <div key={action} className="shortcuts__row">
            <dt>
              {keys.map((k, i) => (
                <kbd key={i}>{k}</kbd>
              ))}
            </dt>
            <dd>{action}</dd>
          </div>
        ))}
      </dl>
    </Dialog>
  )
}
