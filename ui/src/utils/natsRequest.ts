// One request from a dashboard widget. "one" takes the first reply, as
// request/reply does. "all" collects every reply that arrives before the
// timeout (scatter-gather), or stops early at maxReplies.

import { NoRespondersError } from '@nats-io/nats-core'
import type { NatsConnection } from '@nats-io/nats-core'
import { decodeBytes } from '@/utils/encoding'
import type { ReplyMode } from '@/types/dashboard'
export type { ReplyMode }

export interface RequestOptions {
  timeout: number
  replies?: ReplyMode
  /** "all" only. Stop at this many replies. 0 or unset waits for the timeout. */
  maxReplies?: number
}

export interface Reply {
  data: string
  /** Milliseconds from the request to this reply. */
  latency: number
}

/**
 * Sends the request and returns the replies. In "one" mode a timeout or no
 * responders throws, as before. In "all" mode no reply is an empty list.
 */
export async function sendRequest(
  nc: NatsConnection,
  subject: string,
  payload: Uint8Array,
  opts: RequestOptions,
): Promise<Reply[]> {
  const start = Date.now()

  if ((opts.replies ?? 'one') === 'one') {
    const msg = await nc.request(subject, payload, { timeout: opts.timeout })
    return [{ data: decodeBytes(msg.data), latency: Date.now() - start }]
  }

  const max = opts.maxReplies && opts.maxReplies > 0 ? opts.maxReplies : 0
  const replies: Reply[] = []
  try {
    const iter = await nc.requestMany(subject, payload, max
      ? { strategy: 'count', maxMessages: max, maxWait: opts.timeout }
      : { strategy: 'timer', maxWait: opts.timeout })
    for await (const m of iter) {
      replies.push({ data: decodeBytes(m.data), latency: Date.now() - start })
    }
  } catch (e) {
    const cause = (e as { cause?: unknown })?.cause ?? e
    if (!(cause instanceof NoRespondersError)) throw e
  }
  return replies
}

export interface ResponseView {
  data: string
  latency?: number
  /** Set in "all" mode: how many replies came back. */
  count?: number
}

/** What the response modal shows for a list of replies. */
export function toResponseView(replies: Reply[], mode: ReplyMode | undefined, timeout: number): ResponseView {
  if ((mode ?? 'one') === 'one') {
    return { data: replies[0]?.data ?? '', latency: replies[0]?.latency }
  }
  if (replies.length === 0) {
    return { data: `No replies in ${timeout}ms`, count: 0 }
  }
  const parse = (s: string): unknown => {
    try { return JSON.parse(s) } catch { return s }
  }
  return {
    data: JSON.stringify(replies.map(r => ({ latency_ms: r.latency, reply: parse(r.data) }))),
    latency: replies[replies.length - 1].latency,
    count: replies.length,
  }
}
