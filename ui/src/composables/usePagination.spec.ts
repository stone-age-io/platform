import { beforeEach, describe, expect, it, vi } from 'vitest'
import { ref } from 'vue'

const getList = vi.hoisted(() => vi.fn())
const toastError = vi.hoisted(() => vi.fn())
vi.mock('@/utils/pb', () => ({ pb: { collection: () => ({ getList }) } }))
vi.mock('@/composables/useToast', () => ({ useToast: () => ({ error: toastError }) }))

import { usePagination } from './usePagination'

const reply = (id: string, page = 1) => ({ items: [{ id }], page, totalPages: 3, totalItems: 3 })

beforeEach(() => {
  getList.mockReset()
  toastError.mockReset()
  vi.spyOn(console, 'error').mockImplementation(() => {})
})

describe('usePagination', () => {
  it('ignores a reply that a newer request has overtaken', async () => {
    let answerSlow!: (value: unknown) => void
    getList.mockReturnValueOnce(new Promise(resolve => { answerSlow = resolve }))
    getList.mockResolvedValueOnce(reply('pump'))
    const list = usePagination('things')

    const slow = list.load({ filter: 'pu' })
    await list.load({ filter: 'pump' })
    answerSlow(reply('pu'))
    await slow

    expect(list.items.value.map(i => i.id)).toEqual(['pump'])
    expect(list.loading.value).toBe(false)
  })

  it('keeps loading until the newest request answers, and ignores an old failure', async () => {
    let answerNew!: (value: unknown) => void
    getList.mockRejectedValueOnce(new Error('old'))
    getList.mockReturnValueOnce(new Promise(resolve => { answerNew = resolve }))
    const list = usePagination('things')

    const old = list.load({ filter: 'pu' })
    const newest = list.load({ filter: 'pump' })
    await old
    expect(list.loading.value).toBe(true)
    expect(list.error.value).toBeNull()
    expect(toastError).not.toHaveBeenCalled()

    answerNew(reply('pump'))
    await newest
    expect(list.loading.value).toBe(false)
  })

  it('reports a failed page change and stays on the page it is showing', async () => {
    getList.mockResolvedValueOnce(reply('first'))
    getList.mockRejectedValueOnce(new Error('server down'))
    const list = usePagination('things')

    await list.load()
    await list.nextPage()

    expect(list.items.value.map(i => i.id)).toEqual(['first'])
    expect(list.page.value).toBe(1)
    expect(toastError).toHaveBeenCalledOnce()
  })

  it('falls back to the last page when the one asked for is past the end', async () => {
    getList.mockResolvedValueOnce({ items: [], page: 9, totalPages: 3, totalItems: 60 })
    getList.mockResolvedValueOnce(reply('last', 3))
    const list = usePagination('things', 20, ref(9))

    await list.load()

    expect(list.page.value).toBe(3)
    expect(list.items.value.map(i => i.id)).toEqual(['last'])
    expect(list.loading.value).toBe(false)
  })
})
