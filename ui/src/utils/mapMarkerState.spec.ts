import { describe, expect, it } from 'vitest'
import { dynamicMarkerState } from './mapMarkerState'
import type { KvRow } from '@/composables/useNatsKvWatcher'
import type { DynamicMarkerState } from '@/types/dashboard'

const NOW = 1_800_000_000_000
const row = (data: Record<string, any>, ageMs = 0): KvRow => ({
  key: 'vehicles.T1',
  keySuffix: 'T1',
  revision: 7,
  timestamp: new Date(NOW - ageMs),
  data,
})

const cfg: DynamicMarkerState = {
  path: '$.state',
  mappings: [
    { id: '1', value: 'moving', color: 'green', label: 'Moving' },
    { id: '2', value: 'false', color: 'red' },
  ],
  defaultColor: 'blue',
  stalenessThreshold: 60_000,
}

describe('dynamicMarkerState', () => {
  it('maps the value at the path', () => {
    expect(dynamicMarkerState(cfg, row({ state: 'moving' }), NOW))
      .toMatchObject({ color: 'green', label: 'Moving', stale: false })
  })

  it('maps a value that is false, not only a truthy one', () => {
    expect(dynamicMarkerState(cfg, row({ state: false }), NOW).color).toBe('red')
  })

  it('takes the default for an unmapped or a missing value', () => {
    expect(dynamicMarkerState(cfg, row({ state: 'idle' }), NOW)).toMatchObject({ color: 'blue', label: 'idle' })
    expect(dynamicMarkerState(cfg, row({}), NOW)).toMatchObject({ color: 'blue', label: 'Unknown' })
  })

  it('goes stale by the age of the entry, over any mapped colour', () => {
    const old = row({ state: 'moving' }, 60_001)
    expect(dynamicMarkerState(cfg, old, NOW)).toMatchObject({ label: 'Stale', stale: true })
    expect(dynamicMarkerState({ ...cfg, showStale: false }, old, NOW).color).toBe('green')
  })

  // The server stamps the entry, and its clock can be ahead of the browser's.
  it('does not call an entry from slightly in the future stale', () => {
    expect(dynamicMarkerState(cfg, row({ state: 'moving' }, -5_000), NOW).stale).toBe(false)
  })

  it('shows only live or stale when there is no path', () => {
    const noPath = { ...cfg, path: '' }
    expect(dynamicMarkerState(noPath, row({ state: 'moving' }), NOW))
      .toEqual({ color: 'blue', label: '', blink: false, stale: false })
    expect(dynamicMarkerState(noPath, row({}, 60_001), NOW)).toMatchObject({ label: 'Stale', stale: true })
  })

  it('reads a meta-path', () => {
    const byRevision = { ...cfg, path: '__revision__', mappings: [{ id: '1', value: '7', color: 'teal' }] }
    expect(dynamicMarkerState(byRevision, row({}), NOW).color).toBe('teal')
  })
})
