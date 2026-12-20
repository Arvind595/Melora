import { DAY, cached } from './cache'
import { RequestQueue, fetchJson, type ScheduleOptions } from './http'
import type { MbRelation } from './musicbrainz/types'

/**
 * Wikipedia summaries for artists and albums, found through the Wikidata link
 * on MusicBrainz. Uses the MediaWiki Action API, which allows anonymous CORS
 * requests with origin=*.
 */

const wikiQueue = new RequestQueue(250)

export interface WikiSummary {
  title: string
  extract: string
  url: string
  thumbnail?: string
  lang: string
}

interface WbEntities {
  entities?: Record<string, { sitelinks?: Record<string, { site: string; title: string }> }>
}

interface WpQuery {
  query?: {
    pages?: Array<{
      title: string
      missing?: boolean
      extract?: string
      fullurl?: string
      thumbnail?: { source: string }
    }>
  }
}

function apiUrl(base: string, params: Record<string, string>): string {
  const search = new URLSearchParams({ format: 'json', formatversion: '2', origin: '*', ...params })
  return `${base}?${search.toString()}`
}

/** Trims to whole sentences under `max` characters. */
export function trimExtract(text: string, max = 700): string {
  const clean = text.replace(/\s+/g, ' ').trim()
  if (clean.length <= max) return clean
  const cut = clean.slice(0, max)
  const end = cut.lastIndexOf('. ')
  return end > max * 0.5 ? cut.slice(0, end + 1) : `${cut.trimEnd()}…`
}

function titleFromWikipediaUrl(url: string): { lang: string; title: string } | undefined {
  const m = /^https?:\/\/([a-z-]+)\.wikipedia\.org\/wiki\/(.+)$/i.exec(url)
  if (!m) return undefined
  try {
    return { lang: m[1], title: decodeURIComponent(m[2]).replace(/_/g, ' ') }
  } catch {
    return undefined
  }
}

async function resolveTitle(
  relations: MbRelation[],
  lang: string,
  options: ScheduleOptions,
): Promise<{ lang: string; title: string } | undefined> {
  const wikidata = relations.find((r) => r.type === 'wikidata')?.url?.resource
  const qid = wikidata ? /Q\d+/.exec(wikidata)?.[0] : undefined
  if (qid) {
    const data = await fetchJson<WbEntities>(
      wikiQueue,
      apiUrl('https://www.wikidata.org/w/api.php', {
        action: 'wbgetentities',
        ids: qid,
        props: 'sitelinks',
        sitefilter: lang === 'en' ? 'enwiki' : `${lang}wiki|enwiki`,
      }),
      { ...options, retries: 1 },
    )
    const links = data.entities?.[qid]?.sitelinks
    const link = links?.[`${lang}wiki`] ?? links?.enwiki
    if (link) return { lang: link.site.replace(/wiki$/, ''), title: link.title }
  }
  const direct = relations.find((r) => r.type === 'wikipedia')?.url?.resource
  return direct ? titleFromWikipediaUrl(direct) : undefined
}

export async function getWikiSummary(
  relations: MbRelation[] | undefined,
  lang = 'en',
  options: ScheduleOptions = {},
): Promise<WikiSummary | null> {
  if (!relations?.length) return null
  const anchor = relations.find((r) => r.type === 'wikidata' || r.type === 'wikipedia')?.url
    ?.resource
  if (!anchor) return null
  return cached(`wiki:${lang}:${anchor}`, 7 * DAY, async () => {
    const target = await resolveTitle(relations, lang, options)
    if (!target) return null
    const data = await fetchJson<WpQuery>(
      wikiQueue,
      apiUrl(`https://${target.lang}.wikipedia.org/w/api.php`, {
        action: 'query',
        prop: 'extracts|pageimages|info',
        exintro: '1',
        explaintext: '1',
        piprop: 'thumbnail',
        pithumbsize: '600',
        inprop: 'url',
        redirects: '1',
        titles: target.title,
      }),
      { ...options, retries: 1 },
    )
    const page = data.query?.pages?.[0]
    if (!page || page.missing) return null
    return {
      title: page.title,
      extract: trimExtract(page.extract ?? ''),
      url:
        page.fullurl ??
        `https://${target.lang}.wikipedia.org/wiki/${encodeURIComponent(page.title)}`,
      thumbnail: page.thumbnail?.source,
      lang: target.lang,
    }
  })
}
