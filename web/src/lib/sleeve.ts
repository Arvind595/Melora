/** Riso ink pairs and helpers for generated sleeves (see components/Sleeve). */

const PAIRS: Array<[string, string]> = [
  ['#ffe800', '#ff48b0'],
  ['#82d8d5', '#3d5588'],
  ['#ff6c2f', '#3d5588'],
  ['#ff48b0', '#0078bf'],
  ['#ffb511', '#914e72'],
  ['#f15060', '#00838a'],
  ['#ffe800', '#0078bf'],
  ['#82d8d5', '#ff48b0'],
  ['#ff6c2f', '#00838a'],
  ['#ffb511', '#3d5588'],
  ['#ff48b0', '#765ba7'],
  ['#00a95c', '#3d5588'],
]

export const PAPER = '#f6f4ef'

export function hashString(value: string): number {
  let h = 2166136261
  for (let i = 0; i < value.length; i++) {
    h ^= value.charCodeAt(i)
    h = Math.imul(h, 16777619)
  }
  return h >>> 0
}

export function sleevePair(hash: number): [string, string] {
  return PAIRS[hash % PAIRS.length]
}

/** The two inks a seed's sleeve is printed in. */
export function sleeveInks(seed: string): [string, string] {
  return sleevePair(hashString(seed))
}

export function monogram(title: string): string {
  const words = title
    .replace(/[([{].*?[)\]}]/g, ' ')
    .split(/\s+/)
    .map((w) => w.replace(/^[^\p{L}\p{N}]+/u, ''))
    .filter(Boolean)
  const skip = /^(the|a|an)$/i
  const meaningful = words.length > 1 && skip.test(words[0]) ? words.slice(1) : words
  const letters = meaningful.slice(0, 2).map((w) => Array.from(w)[0] ?? '')
  return letters.join('').toLocaleUpperCase() || '♪'
}
