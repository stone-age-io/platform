import { describe, it, expect, vi } from 'vitest'
import { NoRespondersError } from '@nats-io/nats-core'
import type { NatsConnection } from '@nats-io/nats-core'
import { sendRequest, toResponseView } from './natsRequest'

const enc = (s: string) => new TextEncoder().encode(s)
const msg = (s: string) => ({ data: enc(s) })

async function* gen(items: string[]) {
  for (const i of items) yield msg(i)
}

function fakeNc(over: Partial<Record<'request' | 'requestMany', unknown>>): NatsConnection {
  return over as unknown as NatsConnection
}

describe('sendRequest', () => {
  it('"one" makes a single request and returns its reply', async () => {
    const request = vi.fn().mockResolvedValue(msg('{"ok":true}'))
    const replies = await sendRequest(fakeNc({ request }), 'svc.a', enc('{}'), { timeout: 500 })
    expect(request).toHaveBeenCalledWith('svc.a', enc('{}'), { timeout: 500 })
    expect(replies.map(r => r.data)).toEqual(['{"ok":true}'])
  })

  it('"one" still throws on a timeout', async () => {
    const request = vi.fn().mockRejectedValue(new Error('TIMEOUT'))
    await expect(sendRequest(fakeNc({ request }), 's', enc(''), { timeout: 10 })).rejects.toThrow('TIMEOUT')
  })

  it('"all" collects every reply until the timeout', async () => {
    const requestMany = vi.fn().mockResolvedValue(gen(['a', 'b', 'c']))
    const replies = await sendRequest(fakeNc({ requestMany }), 's', enc(''), { timeout: 2000, replies: 'all' })
    expect(requestMany).toHaveBeenCalledWith('s', enc(''), { strategy: 'timer', maxWait: 2000 })
    expect(replies.map(r => r.data)).toEqual(['a', 'b', 'c'])
  })

  it('"all" with maxReplies stops at that count', async () => {
    const requestMany = vi.fn().mockResolvedValue(gen(['a', 'b']))
    await sendRequest(fakeNc({ requestMany }), 's', enc(''), { timeout: 2000, replies: 'all', maxReplies: 2 })
    expect(requestMany).toHaveBeenCalledWith('s', enc(''), { strategy: 'count', maxMessages: 2, maxWait: 2000 })
  })

  it('"all" with no responders is an empty list, not an error', async () => {
    const requestMany = vi.fn().mockRejectedValue(Object.assign(new Error('x'), { cause: new NoRespondersError('s') }))
    const replies = await sendRequest(fakeNc({ requestMany }), 's', enc(''), { timeout: 100, replies: 'all' })
    expect(replies).toEqual([])
  })

  it('"all" still throws any other error', async () => {
    const requestMany = vi.fn().mockRejectedValue(new Error('Permissions Violation'))
    await expect(sendRequest(fakeNc({ requestMany }), 's', enc(''), { timeout: 100, replies: 'all' }))
      .rejects.toThrow('Permissions Violation')
  })
})

describe('toResponseView', () => {
  it('"one" shows the reply as it is', () => {
    expect(toResponseView([{ data: '{"a":1}', latency: 12 }], 'one', 1000))
      .toEqual({ data: '{"a":1}', latency: 12 })
  })

  it('"all" lists each reply with its latency, and the count', () => {
    const v = toResponseView([{ data: '{"a":1}', latency: 5 }, { data: 'plain', latency: 9 }], 'all', 1000)
    expect(v.count).toBe(2)
    expect(v.latency).toBe(9)
    expect(JSON.parse(v.data)).toEqual([
      { latency_ms: 5, reply: { a: 1 } },
      { latency_ms: 9, reply: 'plain' },
    ])
  })

  it('"all" with no replies says so', () => {
    expect(toResponseView([], 'all', 2000)).toEqual({ data: 'No replies in 2000ms', count: 0 })
  })
})
