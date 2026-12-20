import { DAY, cached } from './cache'
import { RequestQueue, fetchJson, type ScheduleOptions } from './http'
import type { SongEntity } from './types'

/**
 * ListenBrainz (also by MetaBrainz) knows how often recordings are played,
 * which MusicBrainz does not. Used for an artist's "Popular songs".
 */

const lbQueue = new RequestQueue(400)

interface LbTopRecording {
  artist_mbids?: string[]
  artist_name: string
  caa_id?: number | null
  caa_release_mbid?: string | null
  length?: number | null
  recording_mbid: string
  recording_name: string
  release_mbid?: string | null
  release_name?: string | null
  total_listen_count?: number
  total_user_count?: number
}

export interface PopularSong extends SongEntity {
  listenCount: number
  listenerCount: number
}

export async function getTopSongs(
  artistMbid: string,
  artistName: string,
  options: ScheduleOptions = {},
): Promise<PopularSong[]> {
  const url = `https://api.listenbrainz.org/1/popularity/top-recordings-for-artist/${artistMbid}`
  const rows = await cached(`lb:top:${artistMbid}`, DAY, () =>
    fetchJson<LbTopRecording[]>(lbQueue, url, { ...options, retries: 1 }),
  )
  if (!Array.isArray(rows)) return []
  return rows
    .filter((r) => r.recording_mbid && r.recording_name)
    .map((r) => ({
      type: 'recording' as const,
      mbid: r.recording_mbid,
      title: r.recording_name,
      artistCredit: r.artist_name || artistName,
      artists: (r.artist_mbids?.length ? r.artist_mbids : [artistMbid]).map((id, i) => ({
        id,
        name: i === 0 && id === artistMbid ? artistName : r.artist_name,
      })),
      album: r.release_name ?? undefined,
      releaseMbid: r.caa_release_mbid ?? r.release_mbid ?? undefined,
      lengthMs: r.length ?? undefined,
      genres: [],
      listenCount: r.total_listen_count ?? 0,
      listenerCount: r.total_user_count ?? 0,
    }))
}
