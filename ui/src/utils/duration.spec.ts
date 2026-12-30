import { describe, it, expect } from 'vitest'
import { parseDurationMs } from './duration'

// Each caller owns its fallback, so null must mean exactly "no usable duration".

describe('parseDurationMs', () => {
  it.each([
    ['30s', 30_000],
    ['5m', 300_000],
    ['2h', 7_200_000],
    ['7d', 604_800_000],
    ['1h30m', 5_400_000],
    [' 10m ', 600_000],
    ['1w', 604_800_000],
    ['10 minutes', 600_000],
    ['2 Hours 30 min', 9_000_000],
  ])('%s → %d ms', (input, ms) => {
    expect(parseDurationMs(input)).toBe(ms)
  })

  it.each([undefined, null, '', '   ', 'abc', '0', '0m'])('%s → null', (input) => {
    expect(parseDurationMs(input as any)).toBeNull()
  })

  // Each of these used to be read as something else: "1mo" as one minute.
  it.each(['1mo', '3 months', '1y', '30', '5m later', '1h30', '-5m'])('%s → null, never a guess', (input) => {
    expect(parseDurationMs(input)).toBeNull()
  })

  it('reads ms as its own unit, not as minutes', () => {
    expect(parseDurationMs('500ms')).toBe(500)
    expect(parseDurationMs('1m30s500ms')).toBe(90_500)
  })
})
