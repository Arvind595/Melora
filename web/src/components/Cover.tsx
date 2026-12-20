import { useState } from 'react'
import { coverSources, type CoverSize, type CoverSource } from '../lib/coverart'
import { Sleeve } from './Sleeve'

/** URLs that already failed this session, so lists don't retry dead images. */
const failed = new Set<string>()

interface CoverProps {
  source: CoverSource
  title: string
  size?: CoverSize
  shape?: 'square' | 'round'
  className?: string
  eager?: boolean
}

/**
 * Album art with a generated sleeve underneath. The sleeve shows while the
 * image loads and stays if there is no art.
 */
export function Cover({
  source,
  title,
  size = 250,
  shape = 'square',
  className = '',
  eager,
}: CoverProps) {
  const sources = coverSources(source, size).filter((u) => !failed.has(u))
  const sourceKey = sources.join('|')
  const [state, setState] = useState<{ key: string; index: number; loaded: boolean }>({
    key: sourceKey,
    index: 0,
    loaded: false,
  })
  const current = state.key === sourceKey ? state : { key: sourceKey, index: 0, loaded: false }
  const url = sources[current.index]

  return (
    <div className={`cover cover--${shape} ${className}`}>
      <Sleeve seed={source.mbid} title={title} />
      {url && (
        <img
          key={url}
          src={url}
          alt=""
          loading={eager ? 'eager' : 'lazy'}
          decoding="async"
          draggable={false}
          className={current.loaded ? 'is-loaded' : undefined}
          onLoad={() => setState({ key: sourceKey, index: current.index, loaded: true })}
          onError={() => {
            failed.add(url)
            setState({ key: sourceKey, index: current.index + 1, loaded: false })
          }}
        />
      )}
    </div>
  )
}
