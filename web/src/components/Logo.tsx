/** Melora's sound wave inside a rounded record sleeve. */
export function Logo({ size = 34 }: { size?: number }) {
  return (
    <span className="melora-mark" style={{ width: size, height: size }} aria-hidden="true">
      <i /><i /><i /><i /><i />
    </span>
  )
}
