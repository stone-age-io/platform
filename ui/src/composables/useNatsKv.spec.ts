import { createPinia, setActivePinia } from 'pinia'
import { beforeEach, describe, expect, it, vi } from 'vitest'

const bucket = vi.hoisted(() => ({ made: null as any }))

// Like @nats-io/kv 3.5: open() succeeds for a bucket that does not exist, and
// only the first request to the server says so.
vi.mock('@nats-io/kv', () => ({
  Kvm: class {
    async open() {
      return {
        async watch() {
          if (!bucket.made) throw new Error('stream not found')
          return { stop() {}, async *[Symbol.asyncIterator]() {} }
        },
      }
    }
    async create(_name: string, opts: any) {
      if (!opts.max_bytes) throw Object.assign(new Error('max bytes'), { code: 10113 })
      bucket.made = opts
    }
  },
}))
vi.mock('@/utils/pb', () => ({ pb: { send: vi.fn() } }))
vi.mock('vue', async (original) => ({ ...(await original<object>()), onUnmounted: () => {} }))

import { useNatsStore } from '@/stores/nats'
import { TWIN_BUCKET_MAX_BYTES } from '@/utils/twin'
import { useNatsKv } from './useNatsKv'

describe('useNatsKv', () => {
  beforeEach(() => {
    bucket.made = null
    setActivePinia(createPinia())
    useNatsStore().nc = {} as any
  })

  // Otherwise a new organization is never offered Initialize Bucket.
  it('reports a missing bucket as missing, then creates it with a size when the account needs one', async () => {
    const kv = useNatsKv('twin')
    await kv.init()
    expect(kv.exists.value).toBe(false)
    expect(kv.error.value).toBe(null)
    await expect(kv.put('thing.S01.temp', 20)).rejects.toThrow('not available')

    await kv.createBucket()
    expect(kv.exists.value).toBe(true)
    expect(bucket.made).toMatchObject({ max_bytes: TWIN_BUCKET_MAX_BYTES, history: 10 })
  })
})
