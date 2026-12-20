import { useId } from 'react'

export interface ColumnDatum {
  label: string
  value: number
  /** Accessible / tooltip label, e.g. "1990s". */
  title?: string
}

/**
 * Single-series column chart. Thin columns grow from one baseline with
 * rounded tops; the tallest column carries its value, the rest show theirs on
 * hover or focus. A visually hidden table carries every value.
 */
export function ColumnChart({
  data,
  unit,
  caption,
}: {
  data: ColumnDatum[]
  unit: [string, string]
  caption: string
}) {
  const id = useId()
  const max = Math.max(1, ...data.map((d) => d.value))
  const peak = data.reduce(
    (best, d) => (d.value > best.value ? d : best),
    data[0] ?? { label: '', value: 0 },
  )
  const label = (n: number) => `${n.toLocaleString()} ${n === 1 ? unit[0] : unit[1]}`

  return (
    <figure className="col-chart" aria-labelledby={`${id}-cap`}>
      <figcaption id={`${id}-cap`} className="visually-hidden">
        {caption}
      </figcaption>
      <div className="col-chart__plot" aria-hidden="true">
        {data.map((d) => {
          const pct = (d.value / max) * 100
          return (
            <div key={d.label} className="col-chart__band">
              <div className="col-chart__track">
                {d === peak && d.value > 0 && (
                  <span className="col-chart__value tabular">{d.value}</span>
                )}
                <span
                  className="col-chart__bar"
                  style={{ height: `${Math.max(pct, d.value > 0 ? 3 : 0)}%` }}
                />
              </div>
              <span className="col-chart__tick">{d.label}</span>
              <span className="col-chart__tip" role="presentation">
                {d.title ?? d.label}: {label(d.value)}
              </span>
            </div>
          )
        })}
      </div>
      <table className="visually-hidden">
        <caption>{caption}</caption>
        <thead>
          <tr>
            <th scope="col">Period</th>
            <th scope="col">Count</th>
          </tr>
        </thead>
        <tbody>
          {data.map((d) => (
            <tr key={d.label}>
              <th scope="row">{d.title ?? d.label}</th>
              <td>{label(d.value)}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </figure>
  )
}
