import { describe, it, expect } from 'vitest'
import { extractJsonPath } from './jsonPath'
import { formatColumnValue } from './format'
import { displayValue } from './tableColumns'

// The twin stores bare values, so a table cell's payload is often just `0` or
// `false`. JSONPath itself answers undefined for those, and the cell read "-".
describe('extractJsonPath on a bare value', () => {
  for (const path of [undefined, '', '$', '$.']) {
    it(`returns it unchanged for path ${JSON.stringify(path)}`, () => {
      for (const v of [0, false, '', null, 75.2, true, 'on']) {
        expect(extractJsonPath(v, path)).toBe(v)
      }
    })
  }

  it('shows 0 and false in a table cell', () => {
    const cell = (v: unknown) => displayValue(formatColumnValue(extractJsonPath(v, '$.'), 'text'))
    expect(cell(0)).toBe('0')
    expect(cell(false)).toBe('false')
    expect(cell(null)).toBe('-')
  })

  it('still finds nothing for a field that a bare value cannot have', () => {
    expect(extractJsonPath(0, '$.value')).toBeUndefined()
    expect(extractJsonPath(5, '$.value')).toBeUndefined()
  })
})

describe('extractJsonPath on an object', () => {
  it('reads 0 and false at a path', () => {
    expect(extractJsonPath({ lux: 0, on: false }, '$.lux')).toBe(0)
    expect(extractJsonPath({ lux: 0, on: false }, '$.on')).toBe(false)
  })
})
