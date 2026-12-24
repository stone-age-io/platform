// The path behind a map marker, built from the revisions of its KV key. Pure,
// so it can be tested.

import { JSONPath } from 'jsonpath-plus'
import { MAP_LIMITS } from '@/types/dashboard'

export interface TrailPoint {
  lat: number
  lon: number
  /** When the marker was first and last reported here, in ms. */
  from: number
  until: number
}

/** What the KV watcher needs to collect a trail. */
export interface TrailSpec {
  latPath: string
  lonPath: string
  points: number
}

export const DEFAULT_TRAIL_POINTS = 20
export const DEFAULT_TRAIL_GAP = 10 * 60_000

/** A usable length for whatever an imported dashboard or a cleared field holds. */
export function trailLength(points: unknown): number {
  const n = Math.floor(Number(points))
  if (!points || !Number.isFinite(n)) return DEFAULT_TRAIL_POINTS
  return Math.min(Math.max(n, 2), MAP_LIMITS.MAX_TRAIL_POINTS)
}

function coordinate(data: unknown, path: string): number {
  try {
    return parseFloat(JSONPath({ path, json: data as any, wrap: false }))
  } catch {
    return NaN
  }
}

/**
 * Adds one revision to a trail, oldest point first, and returns that trail.
 * Paths are read here, once per revision, not each time the map redraws.
 *
 * A repeat of the last position only extends that point's stay, so a parked vehicle
 * that keeps reporting does not push its route out of the trail.
 */
export function extendTrail(trail: TrailPoint[], data: unknown, at: number, spec: TrailSpec): TrailPoint[] {
  const lat = coordinate(data, spec.latPath)
  const lon = coordinate(data, spec.lonPath)
  if (Number.isNaN(lat) || Number.isNaN(lon)) return trail

  const last = trail[trail.length - 1]
  if (last && Math.abs(last.lat - lat) < 0.000001 && Math.abs(last.lon - lon) < 0.000001) {
    last.until = at
    return trail
  }
  trail.push({ lat, lon, from: at, until: at })
  if (trail.length > spec.points) trail.shift()
  return trail
}

/**
 * The lines to draw. The trail breaks where nothing was reported for more than
 * `maxGap` between two points (0 never breaks it): a line there would claim a
 * route that nobody reported. A point left alone draws nothing.
 */
export function trailLines(trail: TrailPoint[], maxGap: number): [number, number][][] {
  const lines: [number, number][][] = []
  let line: [number, number][] = []
  trail.forEach((p, i) => {
    if (i > 0 && maxGap > 0 && p.from - trail[i - 1].until > maxGap) {
      lines.push(line)
      line = []
    }
    line.push([p.lat, p.lon])
  })
  lines.push(line)
  return lines.filter(l => l.length > 1)
}
