import { describe, expect, it, vi } from 'vitest'

import { createWithMaxBytes, streamErrorMessage } from './maxBytes'

const refusal = Object.assign(new Error('account requires a stream config to have max bytes set'), { code: 10113 })

describe('createWithMaxBytes', () => {
  // A size on our own servers would cap a bucket that has none today.
  it('sends no size when the server does not ask for one', async () => {
    const create = vi.fn().mockResolvedValue('ok')
    expect(await createWithMaxBytes(create, 100)).toBe('ok')
    expect(create.mock.calls).toEqual([[]])
  })

  it('tries again with the size when the server asks', async () => {
    const create = vi.fn().mockRejectedValueOnce(refusal).mockResolvedValue('ok')
    expect(await createWithMaxBytes(create, 100)).toBe('ok')
    expect(create.mock.calls).toEqual([[], [{ max_bytes: 100 }]])
  })

  it('does not retry any other error', async () => {
    const create = vi.fn().mockRejectedValue(new Error('no permission'))
    await expect(createWithMaxBytes(create, 100)).rejects.toThrow('no permission')
    expect(create).toHaveBeenCalledTimes(1)
  })
})

describe('streamErrorMessage', () => {
  it('says what to do about a missing size, and leaves other errors alone', () => {
    expect(streamErrorMessage(refusal)).toContain('Set Max Bytes')
    expect(streamErrorMessage(new Error('no permission'))).toBe('no permission')
  })
})
