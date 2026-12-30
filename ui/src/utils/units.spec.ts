import { describe, expect, it } from 'vitest'
import { BYTE_UNITS, DURATION_UNITS, bestUnit } from './units'
import { NANOS_PER_DAY, NANOS_PER_HOUR, NANOS_PER_MS } from './duration'

describe('bestUnit', () => {
  it.each([
    [1024 ** 3, 'GB'],
    [100 * 1024 ** 2, 'MB'],
    [1536 * 1024 ** 2, 'MB'],
    [1_000_000, 'Bytes'],
  ])('shows %d bytes in %s', (value, label) => {
    expect(bestUnit(value, BYTE_UNITS).label).toBe(label)
  })

  it.each([
    [365 * NANOS_PER_DAY, 'Days'],
    [36 * NANOS_PER_HOUR, 'Hours'],
    [1.5 * NANOS_PER_HOUR, 'Minutes'],
    [500 * NANOS_PER_MS, 'Seconds'],
  ])('shows %d ns in %s', (value, label) => {
    expect(bestUnit(value, DURATION_UNITS).label).toBe(label)
  })
})
