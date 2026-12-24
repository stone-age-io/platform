import { JSONPath } from 'jsonpath-plus'
import type { KvRow } from '@/composables/useNatsKvWatcher'

/** One value of a watched KV row: a meta-path (`__key__` and friends) or a JSONPath into its data. */
export function rowValue(row: KvRow, path: string | undefined): unknown {
  if (!path) return null
  if (path === '__key__') return row.key
  if (path === '__key_suffix__') return row.keySuffix
  if (path === '__revision__') return row.revision
  if (path === '__timestamp__') return row.timestamp
  try {
    return JSONPath({ path, json: row.data, wrap: false })
  } catch {
    return null
  }
}
