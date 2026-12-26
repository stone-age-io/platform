/**
 * Some NATS accounts refuse a stream or bucket that has no maximum size: every
 * Synadia Cloud account does. Our own servers do not, so nothing gets a size
 * until the server asks for one.
 */

/** JSStreamMaxBytesRequired in nats-server. */
const MAX_BYTES_REQUIRED = 10113

export function needsMaxBytes(err: unknown): boolean {
  return (err as { code?: unknown } | null)?.code === MAX_BYTES_REQUIRED
}

/** The server's message, or what to do about it when a size is missing. */
export function streamErrorMessage(err: any): string {
  return needsMaxBytes(err)
    ? 'This NATS account needs a maximum size. Set Max Bytes, for example 104857600 (100 MiB).'
    : err.message
}

/** Creates without a size, and again with `maxBytes` only if the server asks for one. */
export async function createWithMaxBytes<T>(
  create: (size?: { max_bytes: number }) => Promise<T>,
  maxBytes: number,
): Promise<T> {
  try {
    return await create()
  } catch (err) {
    if (!needsMaxBytes(err)) throw err
    return await create({ max_bytes: maxBytes })
  }
}
