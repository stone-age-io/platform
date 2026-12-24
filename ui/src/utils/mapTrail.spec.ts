import { describe, expect, it } from 'vitest'
import { DEFAULT_TRAIL_POINTS, extendTrail, trailLength, trailLines, type TrailPoint, type TrailSpec } from './mapTrail'

const MIN = 60_000
const spec: TrailSpec = { latPath: '$.lat', lonPath: '$.pos.lon', points: 3 }
const at = (lat: unknown, lon: unknown = 0) => ({ lat, pos: { lon } })

const build = (steps: [unknown, number][], s = spec) =>
  steps.reduce<TrailPoint[]>((t, [data, time]) => extendTrail(t, data, time, s), [])

describe('extendTrail', () => {
  it('keeps the newest points, oldest first', () => {
    const t = build([[at(1), 1], [at(2), 2], [at(3), 3], [at(4), 4]])
    expect(t.map(p => p.lat)).toEqual([2, 3, 4])
  })

  it('skips a revision with no usable position', () => {
    const t = build([[at(1), 1], [{ battery: 80 }, 2], ['not json', 3], [at(null), 4], [at(2), 5]])
    expect(t.map(p => p.lat)).toEqual([1, 2])
  })

  it('reads 0 as a position and a number sent as text', () => {
    expect(build([[at(0), 1], [at('1.5'), 2]]).map(p => p.lat)).toEqual([0, 1.5])
  })

  it('does not let a parked vehicle push its route out', () => {
    const t = build([[at(1), 1], [at(2), 2], [at(2), 3], [at(2), 4], [at(2), 5]])
    expect(t).toEqual([{ lat: 1, lon: 0, from: 1, until: 1 }, { lat: 2, lon: 0, from: 2, until: 5 }])
  })
})

describe('trailLines', () => {
  const p = (lat: number, time: number): TrailPoint => ({ lat, lon: 0, from: time, until: time })

  it('is one line when nothing went quiet', () => {
    expect(trailLines([p(1, 0), p(2, MIN), p(3, 2 * MIN)], 10 * MIN)).toEqual([[[1, 0], [2, 0], [3, 0]]])
  })

  it('breaks over a gap, and draws nothing for a point left alone', () => {
    const t = [p(1, 0), p(2, MIN), p(3, 60 * MIN), p(4, 120 * MIN), p(5, 121 * MIN)]
    expect(trailLines(t, 10 * MIN)).toEqual([[[1, 0], [2, 0]], [[4, 0], [5, 0]]])
  })

  // Parking for longer than the gap is not silence: the vehicle kept reporting.
  it('does not break on either side of a long stay', () => {
    const t = [p(1, 0), { ...p(2, MIN), until: 90 * MIN }, p(3, 91 * MIN)]
    expect(trailLines(t, 10 * MIN)).toEqual([[[1, 0], [2, 0], [3, 0]]])
  })

  it('never breaks at 0', () => {
    expect(trailLines([p(1, 0), p(2, 600 * MIN)], 0)).toHaveLength(1)
  })

  it('draws nothing for an empty or a one-point trail', () => {
    expect(trailLines([], MIN)).toEqual([])
    expect(trailLines([p(1, 0)], MIN)).toEqual([])
  })
})

describe('trailLength', () => {
  it('stays inside what a KV bucket can hold', () => {
    expect([1, 10, 10.9, 64, 500].map(trailLength)).toEqual([2, 10, 10, 64, 64])
  })

  it('falls back to the default for a cleared or an invalid field', () => {
    expect(['', undefined, null, 0, 'x'].map(trailLength)).toEqual(Array(5).fill(DEFAULT_TRAIL_POINTS))
  })
})
