import { contrastText } from '../lib/services'

/** A small coloured monogram for a music service (not the service's logo). */
export function ServiceBadge({
  color,
  short,
  size = 20,
}: {
  color: string
  short: string
  size?: number
}) {
  return (
    <span
      className="svc-badge"
      aria-hidden="true"
      style={{
        background: color,
        color: contrastText(color),
        width: size,
        height: size,
        fontSize: size * 0.48,
      }}
    >
      {short}
    </span>
  )
}
