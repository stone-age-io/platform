import { JSONPath } from 'jsonpath-plus'

// No path (a widget bound to the whole payload), '$' or '$.': the data as is.
// Not only a shortcut. JSONPath finds nothing in a payload that is itself 0,
// false or "", so a twin value of 0 would look like a missing one.
export function isWholePayload(path?: string): boolean {
  return !path || path === '$' || path === '$.'
}

// Kept out of the subscription manager so pure chart utilities can use it.
export function extractJsonPath(data: any, path?: string): any {
  if (isWholePayload(path)) return data
  try { return JSONPath({ path: path!, json: data, wrap: false }) } catch { return null }
}
