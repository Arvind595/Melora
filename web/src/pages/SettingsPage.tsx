import {
  ArrowDown,
  ArrowUp,
  Download,
  FileJson,
  HardDrive,
  Plus,
  ShieldCheck,
  Trash2,
  Upload,
} from 'lucide-react'
import { useEffect, useRef, useState, type ReactNode } from 'react'
import { useLocation } from 'react-router'
import { Dialog } from '../components/Dialog'
import { Page, PageHeader } from '../components/Page'
import { ServiceBadge } from '../components/ServiceBadge'
import { Tabs } from '../components/Tabs'
import { useToast } from '../context/toast'
import { useItems } from '../hooks/useLibrary'
import {
  backupFileName,
  createBackup,
  importBackup,
  parseBackup,
  toCsv,
  type BackupFile,
} from '../lib/backup'
import { cacheCount, clearCache } from '../lib/cache'
import { db, requestPersistentStorage, storageEstimate } from '../lib/db'
import { downloadText } from '../lib/dom'
import { androidBridge } from '../lib/android'
import { formatBytes, formatDate, plural } from '../lib/format'
import { BUILTIN_SERVICES, getBuiltinService, isValidTemplate } from '../lib/services'
import {
  ACCENTS,
  resetSettings,
  updateSettings,
  useSettings,
  type AccentName,
  type ThemeMode,
} from '../lib/settings'
import { makeId } from '../lib/text'

const REGIONS = [
  'us',
  'gb',
  'in',
  'id',
  'ca',
  'au',
  'nz',
  'ie',
  'de',
  'fr',
  'es',
  'it',
  'nl',
  'se',
  'no',
  'dk',
  'fi',
  'pl',
  'pt',
  'br',
  'mx',
  'ar',
  'cl',
  'co',
  'jp',
  'kr',
  'sg',
  'my',
  'ph',
  'th',
  'vn',
  'ae',
  'sa',
  'tr',
  'za',
  'ng',
  'ke',
  'eg',
  'pk',
  'bd',
  'lk',
  'np',
]
const WIKI_LANGS = [
  'en',
  'hi',
  'ta',
  'te',
  'ml',
  'kn',
  'bn',
  'mr',
  'gu',
  'pa',
  'ur',
  'id',
  'es',
  'fr',
  'de',
  'pt',
  'it',
  'nl',
  'sv',
  'pl',
  'ru',
  'tr',
  'ar',
  'ja',
  'ko',
  'zh',
]

const ACCENT_SWATCH: Record<AccentName, string> = {
  blue: '#1f5fd6',
  violet: '#6b4fd8',
  teal: '#00737a',
  orange: '#c8461a',
}

function displayName(code: string, type: 'region' | 'language'): string {
  try {
    return (
      new Intl.DisplayNames(undefined, { type }).of(
        type === 'region' ? code.toUpperCase() : code,
      ) ?? code
    )
  } catch {
    return code
  }
}

function Section({
  id,
  title,
  children,
  description,
}: {
  id?: string
  title: string
  description?: string
  children: ReactNode
}) {
  return (
    <section className="settings-section" id={id} aria-labelledby={`${id ?? title}-h`}>
      <div className="settings-section__head">
        <h2 id={`${id ?? title}-h`}>{title}</h2>
        {description && <p className="muted">{description}</p>}
      </div>
      <div className="settings-section__body">{children}</div>
    </section>
  )
}

function ServicesEditor() {
  const settings = useSettings()
  const move = (index: number, delta: number) => {
    const next = [...settings.services]
    const [item] = next.splice(index, 1)
    next.splice(index + delta, 0, item)
    updateSettings({ services: next })
  }
  return (
    <ul className="service-list">
      {settings.services.map((pref, index) => {
        const def = getBuiltinService(pref.id)
        if (!def) return null
        return (
          <li key={pref.id} className={`service-list__row${pref.enabled ? '' : ' is-off'}`}>
            <label className="service-list__toggle">
              <input
                type="checkbox"
                className="checkbox"
                checked={pref.enabled}
                onChange={(e) =>
                  updateSettings({
                    services: settings.services.map((s) =>
                      s.id === pref.id ? { ...s, enabled: e.target.checked } : s,
                    ),
                  })
                }
              />
              <ServiceBadge color={def.color} short={def.short} size={24} />
              <span>{def.name}</span>
              {def.kind === 'info' && <span className="muted small">info</span>}
            </label>
            {def.kind === 'player' && (
              <label className="service-list__default">
                <input
                  type="radio"
                  name="default-service"
                  checked={settings.defaultService === pref.id}
                  disabled={!pref.enabled}
                  onChange={() => updateSettings({ defaultService: pref.id })}
                />
                <span>Default</span>
              </label>
            )}
            <span className="service-list__order">
              <button
                type="button"
                className="btn btn--icon btn--ghost btn--sm"
                aria-label={`Move ${def.name} up`}
                disabled={index === 0}
                onClick={() => move(index, -1)}
              >
                <ArrowUp size={14} aria-hidden />
              </button>
              <button
                type="button"
                className="btn btn--icon btn--ghost btn--sm"
                aria-label={`Move ${def.name} down`}
                disabled={index === settings.services.length - 1}
                onClick={() => move(index, 1)}
              >
                <ArrowDown size={14} aria-hidden />
              </button>
            </span>
          </li>
        )
      })}
      {settings.customServices.map((c) => (
        <li key={c.id} className="service-list__row">
          <span className="service-list__toggle">
            <ServiceBadge color={c.color} short={c.name.slice(0, 2)} size={24} />
            <span>{c.name}</span>
            <span className="muted small">custom</span>
          </span>
          <label className="service-list__default">
            <input
              type="radio"
              name="default-service"
              checked={settings.defaultService === c.id}
              onChange={() => updateSettings({ defaultService: c.id })}
            />
            <span>Default</span>
          </label>
          <span className="service-list__order">
            <button
              type="button"
              className="btn btn--icon btn--ghost btn--sm"
              aria-label={`Delete ${c.name}`}
              onClick={() =>
                updateSettings((s) => ({
                  customServices: s.customServices.filter((x) => x.id !== c.id),
                  defaultService: s.defaultService === c.id ? 'spotify' : s.defaultService,
                }))
              }
            >
              <Trash2 size={14} aria-hidden />
            </button>
          </span>
        </li>
      ))}
    </ul>
  )
}

function CustomServiceForm() {
  const [name, setName] = useState('')
  const [template, setTemplate] = useState('')
  const [color, setColor] = useState('#7048e8')
  const valid = name.trim().length > 0 && isValidTemplate(template.trim())
  return (
    <form
      className="custom-service"
      onSubmit={(e) => {
        e.preventDefault()
        if (!valid) return
        updateSettings((s) => ({
          customServices: [
            ...s.customServices,
            { id: makeId('custom-'), name: name.trim(), template: template.trim(), color },
          ],
        }))
        setName('')
        setTemplate('')
      }}
    >
      <label className="field">
        <span className="field__label">Name</span>
        <input
          className="input"
          value={name}
          maxLength={30}
          placeholder="My radio"
          onChange={(e) => setName(e.target.value)}
        />
      </label>
      <label className="field custom-service__url">
        <span className="field__label">Search URL</span>
        <input
          className="input"
          value={template}
          inputMode="url"
          placeholder="https://example.com/search?q={query}"
          onChange={(e) => setTemplate(e.target.value)}
          aria-describedby="template-help"
        />
      </label>
      <label className="field custom-service__color">
        <span className="field__label">Colour</span>
        <input
          type="color"
          className="color-input"
          value={color}
          onChange={(e) => setColor(e.target.value)}
        />
      </label>
      <button type="submit" className="btn" disabled={!valid}>
        <Plus size={16} aria-hidden />
        Add service
      </button>
      <p id="template-help" className="muted small custom-service__help">
        Use {'{query}'} for “title artist”, or {'{title}'} and {'{artist}'} separately.
      </p>
    </form>
  )
}

function DataSection() {
  const toast = useToast()
  const { items } = useItems()
  const fileRef = useRef<HTMLInputElement>(null)
  const [pending, setPending] = useState<{ backup: BackupFile; skipped: number } | null>(null)
  const [applySettings, setApplySettings] = useState(true)
  const [storage, setStorage] = useState<
    { usage: number; quota: number; persisted: boolean } | undefined
  >()
  const [cached, setCached] = useState(0)
  const [confirmDelete, setConfirmDelete] = useState(false)
  const [confirmText, setConfirmText] = useState('')
  const [refresh, setRefresh] = useState(0)

  useEffect(() => {
    void storageEstimate().then(setStorage)
    void cacheCount().then(setCached)
  }, [refresh, items.length])

  const exportJson = async () => {
    const backup = await createBackup(true)
    if (await downloadText(backupFileName(), JSON.stringify(backup, null, 2), 'application/json')) {
      toast({ message: `Exported ${plural(backup.items.length, 'item')}` })
    }
  }

  const onFile = async (file: File) => {
    const result = parseBackup(await file.text())
    if (!result.ok) {
      toast({ message: result.error, tone: 'error' })
      return
    }
    setPending({ backup: result.backup, skipped: result.skipped })
  }

  const runImport = async (mode: 'merge' | 'replace') => {
    if (!pending || (mode === 'replace' && pending.skipped > 0)) return
    const summary = await importBackup(pending.backup, mode, applySettings)
    setPending(null)
    toast({
      message:
        mode === 'replace'
          ? `Restored ${plural(summary.added, 'item')} and ${plural(summary.lists, 'set')}`
          : `Added ${summary.added}, updated ${summary.updated}, ${plural(summary.lists, 'set')} merged`,
    })
  }

  return (
    <>
      <div className="data-actions">
        <button type="button" className="btn btn--primary" onClick={() => void exportJson()}>
          <FileJson size={16} aria-hidden />
          Export backup
        </button>
        <button type="button" className="btn" onClick={() => fileRef.current?.click()}>
          <Upload size={16} aria-hidden />
          Import backup
        </button>
        <button
          type="button"
          className="btn"
          disabled={!items.length}
          onClick={() => downloadText('melora-library.csv', toCsv(items), 'text/csv')}
        >
          <Download size={16} aria-hidden />
          Export CSV
        </button>
        <input
          ref={fileRef}
          type="file"
          accept="application/json,.json"
          hidden
          onChange={(e) => {
            const file = e.target.files?.[0]
            if (file) void onFile(file)
            e.target.value = ''
          }}
        />
      </div>
      <p className="muted small">
        Backups include your library, sets, tags, notes, ratings and settings. To move your
        collection to another device, export here and import there.
      </p>

      <dl className="facts facts--inline">
        <div>
          <dt>Saved items</dt>
          <dd className="tabular">{items.length.toLocaleString()}</dd>
        </div>
        {storage && (
          <div>
            <dt>Storage used</dt>
            <dd className="tabular">
              {formatBytes(storage.usage)} of {formatBytes(storage.quota)}
            </dd>
          </div>
        )}
        <div>
          <dt>Cached lookups</dt>
          <dd className="tabular">{cached.toLocaleString()}</dd>
        </div>
      </dl>

      <div className="data-actions">
        {storage && !storage.persisted && (
          <button
            type="button"
            className="btn"
            onClick={async () => {
              const ok = await requestPersistentStorage()
              toast(
                ok
                  ? { message: 'Your browser will keep this data safe from automatic cleanup' }
                  : {
                      message:
                        'The browser declined. Install the app or bookmark it, then try again.',
                      tone: 'error',
                    },
              )
              setRefresh((n) => n + 1)
            }}
          >
            <ShieldCheck size={16} aria-hidden />
            Protect from automatic cleanup
          </button>
        )}
        {storage?.persisted && (
          <span className="ok-note">
            <ShieldCheck size={16} aria-hidden /> Protected from automatic cleanup
          </span>
        )}
        <button
          type="button"
          className="btn btn--ghost"
          onClick={async () => {
            await clearCache()
            setRefresh((n) => n + 1)
            toast({ message: 'Cleared cached search results' })
          }}
        >
          <HardDrive size={16} aria-hidden />
          Clear cached searches
        </button>
        <button
          type="button"
          className="btn btn--ghost btn--danger"
          onClick={() => setConfirmDelete(true)}
        >
          <Trash2 size={16} aria-hidden />
          Delete everything
        </button>
      </div>

      <Dialog
        open={pending !== null}
        onClose={() => setPending(null)}
        title="Import backup"
        size="sm"
        description={
          pending && (
            <p>
              This backup has {plural(pending.backup.items.length, 'item')} and{' '}
              {plural(pending.backup.lists.length, 'set')}
              {pending.backup.exportedAt
                ? `, made ${formatDate(pending.backup.exportedAt.slice(0, 10))}`
                : ''}
              .
              {pending.skipped > 0 &&
                ` ${plural(pending.skipped, 'entry', 'entries')} could not be read. Merge to import the readable entries.`}
            </p>
          )
        }
        footer={
          <>
            <button
              type="button"
              className="btn btn--ghost btn--danger"
              disabled={pending !== null && pending.skipped > 0}
              onClick={() => void runImport('replace')}
            >
              Replace my library
            </button>
            <button
              type="button"
              className="btn btn--primary"
              onClick={() => void runImport('merge')}
            >
              Merge
            </button>
          </>
        }
      >
        <p className="muted small">
          Merge keeps everything you have and adds what’s new; where an item exists in both, the
          more recent edit wins and tags are combined. Replace makes this backup your whole library.
        </p>
        {pending?.backup.settings && (
          <label className="switch-label">
            <input
              type="checkbox"
              className="switch"
              checked={applySettings}
              onChange={(e) => setApplySettings(e.target.checked)}
            />
            Also restore settings and music services
          </label>
        )}
      </Dialog>

      <Dialog
        open={confirmDelete}
        onClose={() => {
          setConfirmDelete(false)
          setConfirmText('')
        }}
        title="Delete everything?"
        size="sm"
        description={
          <p>
            This removes every saved item, set, note and setting from this browser. Export a backup
            first if you might want it back.
          </p>
        }
        footer={
          <>
            <button
              type="button"
              className="btn btn--ghost"
              onClick={() => setConfirmDelete(false)}
            >
              Cancel
            </button>
            <button
              type="button"
              className="btn btn--danger-solid"
              disabled={confirmText.trim().toLowerCase() !== 'delete'}
              onClick={async () => {
                await db.transaction('rw', db.items, db.lists, async () => {
                  await db.items.clear()
                  await db.lists.clear()
                })
                await clearCache()
                resetSettings()
                setConfirmDelete(false)
                setConfirmText('')
                toast({ message: 'Deleted everything' })
              }}
            >
              Delete everything
            </button>
          </>
        }
      >
        <label className="field">
          <span className="field__label">Type DELETE to confirm</span>
          <input
            className="input"
            value={confirmText}
            onChange={(e) => setConfirmText(e.target.value)}
            autoComplete="off"
          />
        </label>
      </Dialog>
    </>
  )
}

export function SettingsPage() {
  const settings = useSettings()
  const location = useLocation()

  useEffect(() => {
    if (location.hash)
      document.getElementById(location.hash.slice(1))?.scrollIntoView({ block: 'start' })
  }, [location.hash])

  return (
    <Page title="Settings" className="settings">
      <PageHeader title="Settings" />

      <Section title="Appearance and sound" id="appearance">
        <label className="field field--inline">
          <input
            type="checkbox"
            className="switch"
            checked={settings.soundEffects}
            onChange={(e) => updateSettings({ soundEffects: e.target.checked })}
          />
          Sound effects for saving music and creating sets
        </label>
        <div className="field">
          <span className="field__label">Theme</span>
          <Tabs<ThemeMode>
            label="Theme"
            value={settings.theme}
            onChange={(theme) => updateSettings({ theme })}
            items={[
              { value: 'system', label: 'Match device' },
              { value: 'light', label: 'Light' },
              { value: 'dark', label: 'Dark' },
            ]}
          />
        </div>
        <fieldset className="field">
          <legend className="field__label">Accent colour</legend>
          <div className="swatches">
            {ACCENTS.map((a) => (
              <label key={a} className="swatch" style={{ background: ACCENT_SWATCH[a] }}>
                <input
                  type="radio"
                  name="accent"
                  value={a}
                  checked={settings.accent === a}
                  onChange={() => updateSettings({ accent: a })}
                />
                <span className="visually-hidden">{a}</span>
              </label>
            ))}
          </div>
        </fieldset>
      </Section>

      <Section
        title="Music services"
        id="services"
        description="Choose where the Open buttons take you, in your order. Direct links are used when MusicBrainz has them; otherwise the service's search opens."
      >
        <ServicesEditor />
        <label className="switch-label">
          <input
            type="checkbox"
            className="switch"
            checked={settings.preferDesktopApp}
            onChange={(e) => updateSettings({ preferDesktopApp: e.target.checked })}
          />
          {androidBridge ? 'Prefer installed music apps' : 'Prefer the Spotify app when available'}
        </label>
        <label className="field field--inline">
          <span className="field__label">Store region</span>
          <select
            className="select"
            value={settings.region}
            onChange={(e) => updateSettings({ region: e.target.value })}
          >
            {[...new Set([settings.region, ...REGIONS])]
              .map((r) => ({ r, name: displayName(r, 'region') }))
              .sort((a, b) => a.name.localeCompare(b.name))
              .map(({ r, name }) => (
                <option key={r} value={r}>
                  {name}
                </option>
              ))}
          </select>
          <span className="muted small">Used for Apple Music and Amazon Music links.</span>
        </label>
        <h3 className="settings-sub">Add your own service</h3>
        <CustomServiceForm />
      </Section>

      <Section title="Search and details" id="search">
        <label className="switch-label">
          <input
            type="checkbox"
            className="switch"
            checked={settings.showAllVersions}
            onChange={(e) => updateSettings({ showAllVersions: e.target.checked })}
          />
          Show every version of a song in search (live, remasters, compilations)
        </label>
        <label className="switch-label">
          <input
            type="checkbox"
            className="switch"
            checked={settings.enrichOnSave}
            onChange={(e) => updateSettings({ enrichOnSave: e.target.checked })}
          />
          After saving, fetch genres, direct service links and artist photos
        </label>
        <label className="field field--inline">
          <span className="field__label">Wikipedia language</span>
          <select
            className="select"
            value={settings.wikiLang}
            onChange={(e) => updateSettings({ wikiLang: e.target.value })}
          >
            {[...new Set([settings.wikiLang, ...WIKI_LANGS])].map((l) => (
              <option key={l} value={l}>
                {displayName(l, 'language')}
              </option>
            ))}
          </select>
          <span className="muted small">Falls back to English when there is no article.</span>
        </label>
      </Section>

      <Section
        title="Your data"
        id="data"
        description="Everything is stored in this browser only. Nothing is uploaded."
      >
        <DataSection />
      </Section>

      <Section title="About" id="about">
        <p>
          Melora {__APP_VERSION__}. Music data from{' '}
          <a
            className="inline-link"
            href="https://musicbrainz.org"
            target="_blank"
            rel="noopener noreferrer"
          >
            MusicBrainz
          </a>{' '}
          (CC0), cover art from the{' '}
          <a
            className="inline-link"
            href="https://coverartarchive.org"
            target="_blank"
            rel="noopener noreferrer"
          >
            Cover Art Archive
          </a>
          , play counts from{' '}
          <a
            className="inline-link"
            href="https://listenbrainz.org"
            target="_blank"
            rel="noopener noreferrer"
          >
            ListenBrainz
          </a>{' '}
          and summaries from Wikipedia (CC BY-SA). Service names belong to their owners.
        </p>
        <p className="muted small">
          Press <kbd>?</kbd> anywhere for keyboard shortcuts. {BUILTIN_SERVICES.length} services
          supported.
        </p>
      </Section>
    </Page>
  )
}
