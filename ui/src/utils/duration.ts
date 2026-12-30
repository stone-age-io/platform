// The one parser for human-readable durations ("30s", "5m", "1h30m", "7d").

export const NANOS_PER_MS = 1_000_000
export const NANOS_PER_SEC = 1_000_000_000
export const NANOS_PER_MIN = 60 * NANOS_PER_SEC
export const NANOS_PER_HOUR = 60 * NANOS_PER_MIN
export const NANOS_PER_DAY = 24 * NANOS_PER_HOUR

const UNIT_NANOS: [RegExp, number][] = [
  [/^(ms|millis(econds?)?)$/, NANOS_PER_MS],
  [/^(s|secs?|seconds?)$/, NANOS_PER_SEC],
  [/^(m|mins?|minutes?)$/, NANOS_PER_MIN],
  [/^(h|hrs?|hours?)$/, NANOS_PER_HOUR],
  [/^(d|days?)$/, NANOS_PER_DAY],
  [/^(w|weeks?)$/, 7 * NANOS_PER_DAY],
]

/**
 * Parse a dashboard duration ("10m", "1h30m", "2 weeks") to milliseconds, or
 * null when it is empty, zero, or has any part this does not know, so each
 * caller picks its own fallback. It never guesses: "1mo" is not one minute, and
 * a number with no unit is not a duration.
 */
export function parseDurationMs(str: string | undefined | null): number | null {
  const s = (str ?? '').trim().toLowerCase()
  if (!/^(\d+(\.\d+)?\s*[a-z]+\s*)+$/.test(s)) return null

  let nanos = 0
  for (const [, amount, name] of s.matchAll(/(\d+(?:\.\d+)?)\s*([a-z]+)/g)) {
    const unit = UNIT_NANOS.find(([re]) => re.test(name))
    if (!unit) return null
    nanos += parseFloat(amount) * unit[1]
  }
  return nanos > 0 ? Math.round(nanos) / NANOS_PER_MS : null
}
