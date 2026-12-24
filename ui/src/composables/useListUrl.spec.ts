// @vitest-environment jsdom
import { flushPromises, mount } from '@vue/test-utils'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h } from 'vue'
import { createMemoryHistory, createRouter, RouterView } from 'vue-router'

import { useListUrl } from './useListUrl'

let unmount = () => {}
afterEach(() => unmount())

async function openList(url: string) {
  let list!: ReturnType<typeof useListUrl>
  const reload = vi.fn()
  const List = defineComponent({
    setup() {
      list = useListUrl('name', reload)
      return () => h('div')
    },
  })
  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      { path: '/things', component: List },
      { path: '/things/:id', component: { render: () => h('div') } },
    ],
  })
  await router.push(url)
  const wrapper = mount(RouterView, { global: { plugins: [router] } })
  unmount = () => wrapper.unmount()
  await flushPromises()

  const state = () => ({ q: list.searchQuery.value, sort: list.sort.value, page: list.page.value })
  return { get list() { return list }, state, reload, router, url: () => router.currentRoute.value.fullPath }
}

describe('useListUrl', () => {
  it('starts from the URL', async () => {
    const t = await openList('/things?q=pump&sort=-created&page=3')
    expect(t.state()).toEqual({ q: 'pump', sort: '-created', page: 3 })
    expect(t.reload).not.toHaveBeenCalled() // the view loads itself on mount
  })

  it('treats a page that is not a positive number as page one', async () => {
    expect((await openList('/things?page=zebra')).state().page).toBe(1)
    unmount()
    expect((await openList('/things?page=-4')).state().page).toBe(1)
  })

  it('writes changes to the URL and leaves defaults out', async () => {
    const t = await openList('/things')
    t.list.searchQuery.value = 'pump'
    t.list.page.value = 2
    await flushPromises()
    expect(t.url()).toBe('/things?q=pump&page=2')

    t.list.searchQuery.value = ''
    await flushPromises()
    expect(t.url()).toBe('/things')
  })

  it('tells "unsorted" apart from the default sort', async () => {
    const t = await openList('/things')
    t.list.sort.value = ''
    await flushPromises()
    expect(t.url()).toBe('/things?sort=')
    unmount()
    expect((await openList('/things?sort=')).state().sort).toBe('')
  })

  it('goes back to page one on a new search or sort', async () => {
    const t = await openList('/things?page=3')
    t.list.searchQuery.value = 'pump'
    expect(t.list.page.value).toBe(1)
    t.list.page.value = 2
    t.list.sort.value = '-name'
    expect(t.list.page.value).toBe(1)
  })

  it('returns to the same rows after opening one and going back', async () => {
    const t = await openList('/things')
    t.list.searchQuery.value = 'pump'
    t.list.page.value = 3
    await flushPromises()
    await t.router.push('/things/abc')
    t.router.back()
    await flushPromises()
    expect(t.state()).toEqual({ q: 'pump', sort: 'name', page: 3 })
  })

  it('follows the URL when a link changes it, then Back', async () => {
    const t = await openList('/things?q=pump&page=3')
    await t.router.push('/things')
    await flushPromises()
    expect(t.state()).toEqual({ q: '', sort: 'name', page: 1 })
    expect(t.reload).toHaveBeenCalledTimes(1)

    t.router.back()
    await flushPromises()
    expect(t.state()).toEqual({ q: 'pump', sort: 'name', page: 3 })
    expect(t.url()).toBe('/things?q=pump&page=3')
    expect(t.reload).toHaveBeenCalledTimes(2)
  })
})
