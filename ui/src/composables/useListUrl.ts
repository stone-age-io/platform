import { ref, watch } from 'vue'
import { useRoute, useRouter, type LocationQueryValue } from 'vue-router'

/**
 * A list's search, sort and page, kept in the URL (`?q=pump&sort=-created&page=3`)
 * so Back, a refresh and a shared link all return to the same rows. Values at
 * their default are left out.
 *
 * Call it before usePagination and useServerSearch and hand them these refs: the
 * URL has then been read before anything watches them. `onUrlChange` reloads the
 * list when the URL changes under it (Back, or the sidebar link to this page).
 */
export function useListUrl(defaultSort = '', onUrlChange: () => void = () => {}) {
  const route = useRoute()
  const router = useRouter()
  const listPath = route.path

  function read() {
    const { q, sort, page } = route.query
    return {
      q: text(q) ?? '',
      sort: text(sort) ?? defaultSort,
      page: Math.max(1, parseInt(text(page) ?? '', 10) || 1),
    }
  }

  const initial = read()
  const searchQuery = ref(initial.q)
  const sort = ref(initial.sort)
  const page = ref(initial.page)

  // A new search or order makes the old page number meaningless. Sync, so a
  // page set after them stands.
  watch([searchQuery, sort], () => { page.value = 1 }, { flush: 'sync' })

  function matchesUrl() {
    const url = read()
    return url.q === searchQuery.value && url.sort === sort.value && url.page === page.value
  }

  watch([searchQuery, sort, page], () => {
    if (matchesUrl()) return
    // Replace, not push: Back should leave the list, not undo each keystroke.
    router.replace({
      query: {
        ...route.query,
        q: searchQuery.value || undefined,
        sort: sort.value === defaultSort ? undefined : sort.value,
        page: page.value > 1 ? page.value : undefined,
      },
    })
  })

  watch(() => route.query, () => {
    // The path differs while this page is being left.
    if (route.path !== listPath || matchesUrl()) return
    const url = read()
    searchQuery.value = url.q
    sort.value = url.sort
    page.value = url.page
    onUrlChange()
  })

  return { searchQuery, sort, page }
}

/** One query value: a repeated key gives an array, and a bare one gives null. */
function text(value: LocationQueryValue | LocationQueryValue[] | undefined): string | undefined {
  const one = Array.isArray(value) ? value[0] : value
  return one === undefined ? undefined : one ?? ''
}
