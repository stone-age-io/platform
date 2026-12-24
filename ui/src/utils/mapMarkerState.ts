// The state of a map marker drawn from a KV entry. Pure, so it can be tested.

import type { KvRow } from '@/composables/useNatsKvWatcher'
import type { DynamicMarkerState } from '@/types/dashboard'
import { markerStateFor, type MarkerState } from './floorplanBindings'
import { rowValue } from './kvRow'

/**
 * Colour and label for one entry, by the floor plan's rules. The age is the
 * entry's own timestamp, so a marker that was already quiet when the dashboard
 * opened is stale from the start.
 *
 * With no path there is no value to map: a live marker takes the default
 * colour and no label, because "Unknown" would be a claim about a value nobody
 * asked for.
 */
export function dynamicMarkerState(cfg: DynamicMarkerState, row: KvRow, now: number): MarkerState {
  const written = row.timestamp.getTime()
  if (cfg.path) return markerStateFor(cfg, rowValue(row, cfg.path), written, now)

  const state = markerStateFor({ ...cfg, mappings: [] }, null, written, now)
  return state.stale ? state : { ...state, label: cfg.defaultLabel || '' }
}
