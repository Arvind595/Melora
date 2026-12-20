import { describe, expect, it } from 'vitest'
import { bohemianStudio, operaGroup, underPressure } from '../test/fixtures'
import { createSetBackup, parseBackup } from './backup'
import {
  toJSPF,
  toLinkList,
  toLinksPage,
  toM3U,
  toXSPF,
  safeFileName,
  escapeXml,
  type ExportMeta,
} from './exporters'
import { mapRecording, mapReleaseGroup } from './musicbrainz/mappers'
import type { CollectionItem } from './types'

function saved<T extends object>(entity: T, key: string): T & Omit<CollectionItem, keyof T> {
  return {
    ...entity,
    key,
    tags: [],
    rating: 0,
    notes: '',
    links: {},
    customLinks: [],
    addedAt: 1,
    updatedAt: 1,
  } as unknown as T & Omit<CollectionItem, keyof T>
}

const song = saved(mapRecording(bohemianStudio), `recording:${bohemianStudio.id}`) as CollectionItem
const duet = {
  ...(saved(mapRecording(underPressure), `recording:${underPressure.id}`) as CollectionItem),
  links: { 'youtube-music': 'https://music.youtube.com/watch?v=abc' },
} as CollectionItem
const album = saved(mapReleaseGroup(operaGroup), `release-group:${operaGroup.id}`) as CollectionItem
const items = [song, duet, album]

const meta: ExportMeta = {
  name: 'Chill & <Calm>',
  description: 'Sunday mornings',
  serviceId: 'youtube-music',
  settings: {
    services: [
      { id: 'spotify', enabled: true },
      { id: 'youtube-music', enabled: true },
    ],
    customServices: [],
    preferDesktopApp: true,
    region: 'in',
  },
}

const now = new Date('2026-12-03T10:00:00Z')

describe('playlist exports', () => {
  it('writes extended M3U with links to the chosen service, songs only', () => {
    const m3u = toM3U(items, meta)
    expect(m3u.split('\n')).toEqual([
      '#EXTM3U',
      '#PLAYLIST:Chill & <Calm>',
      '#EXTINF:354,Queen - Bohemian Rhapsody',
      'https://music.youtube.com/search?q=Bohemian%20Rhapsody%20Queen',
      '#EXTINF:248,Queen & David Bowie - Under Pressure',
      'https://music.youtube.com/watch?v=abc',
      '',
    ])
  })

  it('writes valid, escaped XSPF with MusicBrainz identifiers', () => {
    const xml = toXSPF(items, meta, now)
    expect(xml).toContain('<title>Chill &amp; &lt;Calm&gt;</title>')
    expect(xml).toContain(
      `<identifier>https://musicbrainz.org/recording/${bohemianStudio.id}</identifier>`,
    )
    expect(xml).toContain('<creator>Queen &amp; David Bowie</creator>')
    expect(xml.match(/<track>/g)).toHaveLength(2)
    const doc = new DOMParser().parseFromString(xml, 'application/xml')
    expect(doc.getElementsByTagName('parsererror')).toHaveLength(0)
  })

  it('writes JSPF for ListenBrainz', () => {
    const data = JSON.parse(toJSPF(items, meta, now))
    expect(data.playlist.title).toBe('Chill & <Calm>')
    expect(data.playlist.track).toHaveLength(2)
    expect(data.playlist.track[0]).toEqual({
      title: 'Bohemian Rhapsody',
      creator: 'Queen',
      album: 'A Night at the Opera',
      duration: 354320,
      identifier: [`https://musicbrainz.org/recording/${bohemianStudio.id}`],
    })
  })
})

describe('link exports', () => {
  it('lists every item with a web link, never an app URI', () => {
    const text = toLinkList(items, meta)
    expect(text).toContain(
      'Queen - A Night at the Opera\nhttps://music.youtube.com/search?q=A%20Night%20at%20the%20Opera%20Queen',
    )
    expect(text).not.toContain('spotify:')
  })

  it('builds a standalone links page with a button per service', () => {
    const html = toLinksPage(items, meta, now)
    expect(html.startsWith('<!doctype html>')).toBe(true)
    expect(html).toContain('<title>Chill &amp; &lt;Calm&gt;</title>')
    expect(html.match(/<li>/g)).toHaveLength(3)
    expect(html).toContain(
      'href="https://open.spotify.com/search/Bohemian%20Rhapsody%20Queen/tracks"',
    )
    expect(html).not.toContain('<script')
  })
})

describe('set backup', () => {
  it('round-trips through the backup parser', () => {
    const list = {
      id: 'list-1',
      name: 'Chill',
      description: '',
      group: 'Mood',
      color: '#1c7ed6',
      itemKeys: [song.key],
      createdAt: 1,
      updatedAt: 1,
    }
    const parsed = parseBackup(JSON.stringify(createSetBackup(list, [song])))
    expect(parsed.ok).toBe(true)
    if (parsed.ok) {
      expect(parsed.backup.lists[0]).toMatchObject({
        name: 'Chill',
        group: 'Mood',
        itemKeys: [song.key],
      })
      expect(parsed.backup.items).toHaveLength(1)
    }
  })
})

describe('helpers', () => {
  it('makes safe file names and escapes XML', () => {
    expect(safeFileName('Chill / Late: night?')).toBe('Chill Late night')
    expect(safeFileName('கண்ணே 2026')).toBe('கண்ணே 2026')
    expect(safeFileName('///')).toBe('melora-set')
    expect(escapeXml(`"a" & 'b'`)).toBe('&quot;a&quot; &amp; &apos;b&apos;')
  })
})
