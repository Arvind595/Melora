import { useId } from 'react'
import { PAPER, hashString, monogram, sleevePair } from '../lib/sleeve'

/**
 * A generated two-ink "riso print" sleeve, used wherever cover art is
 * missing (and for artists, who have no covers). Deterministic per seed, so
 * an item always gets the same sleeve.
 */

interface SleeveProps {
  seed: string
  title: string
  className?: string
}

export function Sleeve({ seed, title, className }: SleeveProps) {
  const uid = useId().replace(/:/g, '')
  const h = hashString(seed)
  const [a, b] = sleevePair(h)
  const variant = (h >>> 8) % 4
  const shift = ((h >>> 12) % 30) - 15
  const text = monogram(title)
  const dots = `dots-${uid}`
  const fade = `fade-${uid}`
  const mask = `mask-${uid}`
  const fontSize = text.length > 1 ? 46 : 58

  return (
    <svg
      className={`sleeve ${className ?? ''}`}
      viewBox="0 0 100 100"
      preserveAspectRatio="xMidYMid slice"
      aria-hidden="true"
      focusable="false"
    >
      <defs>
        <pattern
          id={dots}
          width="4.2"
          height="4.2"
          patternUnits="userSpaceOnUse"
          patternTransform="rotate(30)"
        >
          <circle cx="2.1" cy="2.1" r="1.15" fill={b} />
        </pattern>
        <linearGradient id={fade} x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="#fff" stopOpacity="0" />
          <stop offset="1" stopColor="#fff" stopOpacity="1" />
        </linearGradient>
        <mask id={mask}>
          <rect width="100" height="100" fill={`url(#${fade})`} />
        </mask>
      </defs>
      <g style={{ isolation: 'isolate' }}>
        {variant === 0 && (
          <>
            <rect width="100" height="100" fill={a} />
            <rect
              width="100"
              height="100"
              fill={`url(#${dots})`}
              mask={`url(#${mask})`}
              style={{ mixBlendMode: 'multiply' }}
            />
            <circle
              cx={68 + shift / 3}
              cy="66"
              r="40"
              fill={b}
              style={{ mixBlendMode: 'multiply' }}
            />
            {[33, 26, 19].map((r) => (
              <circle
                key={r}
                cx={68 + shift / 3}
                cy="66"
                r={r}
                fill="none"
                stroke={a}
                strokeOpacity="0.35"
                strokeWidth="0.8"
              />
            ))}
            <circle cx={68 + shift / 3} cy="66" r="9" fill={PAPER} />
            <text
              x="8"
              y="40"
              className="sleeve__mono"
              fontSize={fontSize}
              fill={b}
              style={{ mixBlendMode: 'multiply' }}
            >
              {text}
            </text>
          </>
        )}
        {variant === 1 && (
          <>
            <rect width="100" height="100" fill={PAPER} />
            <polygon points={`0,${60 + shift} 100,${30 + shift} 100,100 0,100`} fill={a} />
            <rect
              width="100"
              height="100"
              fill={`url(#${dots})`}
              style={{ mixBlendMode: 'multiply' }}
              opacity="0.55"
            />
            <text
              x="7"
              y="52"
              className="sleeve__mono"
              fontSize={fontSize}
              fill={b}
              style={{ mixBlendMode: 'multiply' }}
            >
              {text}
            </text>
          </>
        )}
        {variant === 2 && (
          <>
            <rect width="100" height="100" fill={PAPER} />
            {[0, 1, 2, 3, 4].map((i) => (
              <rect key={i} x="0" y={i * 22 - 4} width="100" height="11" fill={a} />
            ))}
            {[0, 1, 2].map((i) => (
              <rect
                key={`b${i}`}
                x={i * 36 - 6 + shift / 2}
                y="0"
                width="18"
                height="100"
                fill={b}
                style={{ mixBlendMode: 'multiply' }}
                opacity="0.9"
              />
            ))}
            <rect x="8" y="58" width="84" height="34" fill={PAPER} />
            <text x="12" y="88" className="sleeve__mono" fontSize={fontSize * 0.62} fill={b}>
              {text}
            </text>
          </>
        )}
        {variant === 3 && (
          <>
            <rect width="100" height="100" fill={a} />
            <text
              x={-6 + shift / 3}
              y="112"
              className="sleeve__mono"
              fontSize="128"
              fill={b}
              style={{ mixBlendMode: 'multiply' }}
            >
              {text.slice(0, 1)}
            </text>
            <rect
              width="100"
              height="100"
              fill={`url(#${dots})`}
              mask={`url(#${mask})`}
              style={{ mixBlendMode: 'multiply' }}
              opacity="0.8"
            />
          </>
        )}
      </g>
    </svg>
  )
}
