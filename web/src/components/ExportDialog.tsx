import { ClipboardCopy, Download } from 'lucide-react'
import { useMemo, useState } from 'react'
import { useActions } from '../context/actions'
import { createSetBackup, toCsv, toPlainText } from '../lib/backup'
import { downloadText } from '../lib/dom'
import {
  safeFileName,
  songsOnly,
  toJSPF,
  toLinkList,
  toLinksPage,
  toM3U,
  toXSPF,
  type ExportFormat,
  type ExportMeta,
} from '../lib/exporters'
import { plural } from '../lib/format'
import { enabledServices } from '../lib/services'
import { useSettings } from '../lib/settings'
import type { CollectionItem, MusicList } from '../lib/types'
import { Dialog } from './Dialog'

interface FormatInfo {
  value: ExportFormat
  label: string
  group: string
  ext: string
  mime: string
  songsOnly?: boolean
  usesService?: boolean
  copyable?: boolean
  help: (service: string) => string
}

const FORMATS: FormatInfo[] = [
  {
    value: 'xspf',
    label: 'XSPF playlist',
    group: 'Playlist for another app',
    ext: 'xspf',
    mime: 'application/xspf+xml',
    songsOnly: true,
    usesService: true,
    help: () =>
      'Import the file in a playlist-transfer tool like Soundiiz, then choose Spotify, YouTube Music, Apple Music or another destination.',
  },
  {
    value: 'm3u',
    label: 'M3U playlist',
    group: 'Playlist for another app',
    ext: 'm3u8',
    mime: 'audio/x-mpegurl',
    songsOnly: true,
    usesService: true,
    help: (s) => `Playlist file with ${s} links. Use a playlist-transfer tool to match and import songs.`,
  },
  {
    value: 'jspf',
    label: 'JSPF for ListenBrainz',
    group: 'Playlist for another app',
    ext: 'jspf',
    mime: 'application/json',
    songsOnly: true,
    help: () =>
      'The playlist format ListenBrainz uses. Songs are identified by their MusicBrainz IDs.',
  },
  {
    value: 'text',
    label: 'Artist - Title lines',
    group: 'Playlist for another app',
    ext: 'txt',
    mime: 'text/plain',
    copyable: true,
    help: () =>
      'Paste into TuneMyMusic or Soundiiz (import from text) to rebuild this as a playlist in your app.',
  },
  {
    value: 'html',
    label: 'Links page',
    group: 'Links',
    ext: 'html',
    mime: 'text/html',
    help: () =>
      'One web page with a button for each of your music services under every item. Open it on any device or send it to a friend.',
  },
  {
    value: 'links',
    label: 'Links list',
    group: 'Links',
    ext: 'txt',
    mime: 'text/plain',
    usesService: true,
    copyable: true,
    help: (s) => `Plain text with each item and its ${s} link, ready to paste into a chat or note.`,
  },
  {
    value: 'csv',
    label: 'Spreadsheet (CSV)',
    group: 'Backup and data',
    ext: 'csv',
    mime: 'text/csv',
    help: () =>
      'Opens in Excel or Google Sheets, with tags, ratings and notes. TuneMyMusic and Soundiiz accept it as well.',
  },
  {
    value: 'backup',
    label: 'Melora backup',
    group: 'Backup and data',
    ext: 'json',
    mime: 'application/json',
    help: () =>
      'Keeps everything, including notes, tags and ratings. Import it in Settings on this or another device.',
  },
]

interface Props {
  open: boolean
  onClose: () => void
  name: string
  description?: string
  items: CollectionItem[]
  /** The set being exported, so a backup recreates it. */
  list?: MusicList
}

export function ExportDialog({ open, onClose, name, description, items, list }: Props) {
  const settings = useSettings()
  const { copy } = useActions()
  const players = useMemo(() => enabledServices(settings, 'player'), [settings])
  const [saving, setSaving] = useState(false)
  const [format, setFormat] = useState<ExportFormat>('xspf')
  const [serviceId, setServiceId] = useState(settings.defaultService)
  const info = FORMATS.find((f) => f.value === format) ?? FORMATS[0]
  const service = players.find((p) => p.id === serviceId) ?? players[0]
  const songs = songsOnly(items).length
  const skipped = info.songsOnly ? items.length - songs : 0

  const build = (): string => {
    const meta: ExportMeta = { name, description, serviceId: service?.id ?? '', settings }
    switch (format) {
      case 'm3u':
        return toM3U(items, meta)
      case 'xspf':
        return toXSPF(items, meta)
      case 'jspf':
        return toJSPF(items, meta)
      case 'html':
        return toLinksPage(items, meta)
      case 'links':
        return toLinkList(items, meta)
      case 'text':
        return toPlainText(items)
      case 'csv':
        return toCsv(items)
      case 'backup':
        return JSON.stringify(createSetBackup(list, items), null, 2)
    }
  }

  const groups = [...new Set(FORMATS.map((f) => f.group))]
  const empty = info.songsOnly ? songs === 0 : items.length === 0

  return (
    <Dialog
      open={open}
      onClose={onClose}
      title={`Export “${name}”`}
      size="md"
      description={
        <p className="muted">
          {plural(items.length, 'item')}
          {songs !== items.length ? `, ${plural(songs, 'song')}` : ''}
        </p>
      }
      footer={
        <>
          {info.copyable && (
            <button
              type="button"
              className="btn"
              disabled={empty}
              onClick={() => void copy(build(), `Copied ${info.label.toLowerCase()}`)}
            >
              <ClipboardCopy size={16} aria-hidden />
              Copy
            </button>
          )}
          <button
            type="button"
            className="btn btn--primary"
            disabled={empty || saving}
            onClick={async () => {
              setSaving(true)
              try {
                if (await downloadText(`${safeFileName(name)}.${info.ext}`, build(), info.mime)) onClose()
              } finally {
                setSaving(false)
              }
            }}
          >
            <Download size={16} aria-hidden />
            Download .{info.ext}
          </button>
        </>
      }
    >
      <div className="export">
        {groups.map((group) => (
          <fieldset key={group} className="export__group">
            <legend className="field__label">{group}</legend>
            {FORMATS.filter((f) => f.group === group).map((f) => (
              <label
                key={f.value}
                className={`export__option${format === f.value ? ' is-on' : ''}`}
              >
                <input
                  type="radio"
                  name="export-format"
                  value={f.value}
                  checked={format === f.value}
                  onChange={() => setFormat(f.value)}
                />
                <span>{f.label}</span>
              </label>
            ))}
          </fieldset>
        ))}
      </div>
      <p className="export__help">{info.help(service?.name ?? 'your music app')}</p>
      {info.usesService && players.length > 0 && (
        <label className="field field--inline">
          <span className="field__label">Links open in</span>
          <select
            className="select"
            value={service?.id}
            onChange={(e) => setServiceId(e.target.value)}
          >
            {players.map((p) => (
              <option key={p.id} value={p.id}>
                {p.name}
              </option>
            ))}
          </select>
        </label>
      )}
      {skipped > 0 && (
        <p className="muted small">
          Playlist files hold songs only, so{' '}
          {plural(skipped, 'album or artist', 'albums and artists')} will be left out.
        </p>
      )}
      {empty && <p className="muted small">There are no songs to put in this file yet.</p>}
    </Dialog>
  )
}
