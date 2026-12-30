// A stored number (bytes, nanoseconds) shown as an amount and a unit.

import { NANOS_PER_DAY, NANOS_PER_HOUR, NANOS_PER_MIN, NANOS_PER_SEC } from './duration'

export interface Unit {
  label: string
  /** How many base units one of these is. */
  size: number
}

/** Smallest first, 1024-based like formatBytes. */
export const BYTE_UNITS: Unit[] = [
  { label: 'Bytes', size: 1 },
  { label: 'KB', size: 1024 },
  { label: 'MB', size: 1024 ** 2 },
  { label: 'GB', size: 1024 ** 3 },
]

/** Smallest first, in nanoseconds. No months: they differ in length. */
export const DURATION_UNITS: Unit[] = [
  { label: 'Seconds', size: NANOS_PER_SEC },
  { label: 'Minutes', size: NANOS_PER_MIN },
  { label: 'Hours', size: NANOS_PER_HOUR },
  { label: 'Days', size: NANOS_PER_DAY },
]

/** The largest unit that shows `value` as a whole number, else the smallest unit. */
export function bestUnit(value: number, units: Unit[]): Unit {
  return [...units].reverse().find(u => value % u.size === 0) ?? units[0]
}
