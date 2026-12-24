import { ref, computed, type Ref } from 'vue'
import { useToast } from '@/composables/useToast'
import { pb } from '@/utils/pb'
import type { BaseRecord } from '@/types/pocketbase'

/**
 * Page-at-a-time loading of a PocketBase collection. Pass the same options to
 * every call (load and the pager functions), or a page change drops the filter.
 * Pass `page` from useListUrl to keep it in the URL.
 */
export function usePagination<T extends BaseRecord>(
  collectionName: string,
  perPage = 20,
  page: Ref<number> = ref(1),
) {
  const items = ref<T[]>([])
  const totalPages = ref(1)
  const totalItems = ref(0)
  const loading = ref(false)
  const error = ref<string | null>(null)

  const toast = useToast()
  let latestRequest = 0 // replies can arrive out of order
  let loadedPage = page.value // the page `items` came from

  const hasMore = computed(() => page.value < totalPages.value)
  const hasPrev = computed(() => page.value > 1)

  async function load(options?: {
    filter?: string
    sort?: string
    expand?: string
  }) {
    const request = ++latestRequest
    loading.value = true
    error.value = null
    
    try {
      const queryOptions: Record<string, any> = {}
      
      if (options?.filter) {
        queryOptions.filter = options.filter
      }
      
      if (options?.sort) {
        queryOptions.sort = options.sort
      }
      
      if (options?.expand) {
        queryOptions.expand = options.expand
      }
      
      const result = await pb.collection(collectionName).getList<T>(
        page.value, 
        perPage, 
        queryOptions
      )
      
      if (request !== latestRequest) return

      // Past the end: rows were deleted since this page number was current.
      if (result.items.length === 0 && result.page > Math.max(1, result.totalPages)) {
        page.value = Math.max(1, result.totalPages)
        return await load(options)
      }

      items.value = result.items
      loadedPage = result.page
      totalPages.value = result.totalPages
      totalItems.value = result.totalItems
    } catch (err: any) {
      if (request !== latestRequest) return

      error.value = err.message
      console.error('Pagination error:', err)
      // The old rows stay on screen, so say so, and number them correctly.
      page.value = loadedPage
      toast.error(`Could not load the list: ${err.message}`)
    } finally {
      if (request === latestRequest) loading.value = false
    }
  }

  async function nextPage(options?: {
    filter?: string
    sort?: string
    expand?: string
  }) {
    if (hasMore.value) {
      page.value++
      await load(options)
    }
  }

  async function prevPage(options?: {
    filter?: string
    sort?: string
    expand?: string
  }) {
    if (hasPrev.value) {
      page.value--
      await load(options)
    }
  }

  async function goToPage(
    pageNum: number, 
    options?: {
      filter?: string
      sort?: string
      expand?: string
    }
  ) {
    if (pageNum >= 1 && pageNum <= totalPages.value) {
      page.value = pageNum
      await load(options)
    }
  }

  function reset() {
    page.value = 1
    items.value = []
    totalPages.value = 1
    totalItems.value = 0
    error.value = null
  }

  return {
    items,
    page,
    totalPages,
    totalItems,
    loading,
    error,
    hasMore,
    hasPrev,
    load,
    nextPage,
    prevPage,
    goToPage,
    reset,
  }
}
