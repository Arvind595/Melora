import { describe, expect, it } from 'vitest'
import { formatDuration, formatTotalDuration, plural, shortList, yearOf } from './format'
import {
  baseTitle,
  matchesQuery,
  normalize,
  parseImportText,
  parseSmartQuery,
  similarity,
} from './text'

describe('normalize', () => {
  it('lower-cases, strips accents and punctuation', () => {
    expect(normalize('Beyoncé — Halo!')).toBe('beyonce halo')
    expect(normalize("Don't Stop Me Now")).toBe('dont stop me now')
    expect(normalize('Simon & Garfunkel')).toBe('simon and garfunkel')
  })

  it('keeps combining marks of non-Latin scripts', () => {
    expect(normalize('கண்ணான கண்ணே')).toBe('கண்ணான கண்ணே')
    expect(normalize('तुम ही हो')).toBe('तुम ही हो')
  })
})

describe('matchesQuery', () => {
  it('requires every word somewhere in the text', () => {
    expect(matchesQuery('Bohemian Rhapsody Queen A Night at the Opera', 'queen opera')).toBe(true)
    expect(matchesQuery('Bohemian Rhapsody Queen', 'queen bowie')).toBe(false)
    expect(matchesQuery('anything', '   ')).toBe(true)
  })
})

describe('similarity', () => {
  it('scores identical strings as 1 and unrelated strings low', () => {
    expect(similarity('Bohemian Rhapsody', 'bohemian rhapsody')).toBe(1)
    expect(similarity('Bohemian Rhapsody', 'Bohemian Rapsody')).toBeGreaterThan(0.85)
    expect(similarity('Bohemian Rhapsody', 'Under Pressure')).toBeLessThan(0.3)
    expect(similarity('', 'x')).toBe(0)
  })
})

describe('baseTitle', () => {
  it('removes edition noise but keeps meaningful brackets', () => {
    expect(baseTitle('Bohemian Rhapsody (Remastered 2011)')).toBe('Bohemian Rhapsody')
    expect(baseTitle('Heroes - 2017 Remaster')).toBe('Heroes')
    expect(baseTitle('Song 2 (Live at Glastonbury)')).toBe('Song 2')
    expect(baseTitle('Kun Faya Kun (From "Rockstar")')).toBe('Kun Faya Kun (From "Rockstar")')
    expect(baseTitle('Hey Jude - Take 2')).toBe('Hey Jude - Take 2')
  })
})

describe('parseSmartQuery', () => {
  it('splits "Artist - Title"', () => {
    expect(parseSmartQuery(' Queen  -  Bohemian Rhapsody ')).toEqual({
      text: 'Queen - Bohemian Rhapsody',
      artist: 'Queen',
      title: 'Bohemian Rhapsody',
    })
  })

  it('leaves hyphenated words and plain text alone', () => {
    expect(parseSmartQuery('jay-z')).toEqual({ text: 'jay-z' })
    expect(parseSmartQuery('love')).toEqual({ text: 'love' })
  })
})

describe('parseImportText', () => {
  it('handles numbering, bullets, tabs and durations', () => {
    const text = [
      '# my favourites',
      '1. Queen - Bohemian Rhapsody (5:55)',
      '- A.R. Rahman – Jai Ho',
      'Coldplay\tYellow',
      '',
      'Just A Title 3:20',
    ].join('\n')
    expect(parseImportText(text)).toEqual([
      { raw: '1. Queen - Bohemian Rhapsody (5:55)', artist: 'Queen', title: 'Bohemian Rhapsody' },
      { raw: '- A.R. Rahman – Jai Ho', artist: 'A.R. Rahman', title: 'Jai Ho' },
      { raw: 'Coldplay\tYellow', artist: 'Coldplay', title: 'Yellow' },
      { raw: 'Just A Title 3:20', title: 'Just A Title' },
    ])
  })

  it('supports title-first order', () => {
    expect(parseImportText('Yellow - Coldplay', 'title-artist')).toEqual([
      { raw: 'Yellow - Coldplay', title: 'Yellow', artist: 'Coldplay' },
    ])
  })

  it('keeps full artist names when importing artists', () => {
    expect(parseImportText('1. First Name - Second Name\n• Artist 4:20', 'artist-only')).toEqual([
      { raw: '1. First Name - Second Name', title: 'First Name - Second Name' },
      { raw: '• Artist 4:20', title: 'Artist 4:20' },
    ])
  })
})

describe('format', () => {
  it('formats durations', () => {
    expect(formatDuration(354320)).toBe('5:54')
    expect(formatDuration(3_725_000)).toBe('1:02:05')
    expect(formatDuration(undefined)).toBe('')
    expect(formatTotalDuration(43 * 60000)).toBe('43 min')
    expect(formatTotalDuration(72 * 60000)).toBe('1 hr 12 min')
  })

  it('reads years from partial dates', () => {
    expect(yearOf('1975-10-31')).toBe(1975)
    expect(yearOf('1975')).toBe(1975)
    expect(yearOf('')).toBeUndefined()
  })

  it('pluralises and shortens lists', () => {
    expect(plural(1, 'song')).toBe('1 song')
    expect(plural(3, 'song')).toBe('3 songs')
    expect(shortList(['A', 'B'])).toBe('A & B')
    expect(shortList(['A', 'B', 'C', 'D'])).toBe('A, B +2')
  })
})
