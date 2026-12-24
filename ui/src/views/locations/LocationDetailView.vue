<script setup lang="ts">
import { ImageIcon, MapIcon, MapPin, Navigation } from '@lucide/vue'
import { ref, onMounted, computed, watch, nextTick, onUnmounted } from 'vue'
import { useRouter, useRoute } from 'vue-router'
import { pb } from '@/utils/pb'
import { useToast } from '@/composables/useToast'
import { useConfirm } from '@/composables/useConfirm'
import { useLeafletMap } from '@/composables/useLeafletMap'
import { usePagination } from '@/composables/usePagination'
import { useUIStore } from '@/stores/ui'
import { useNatsStore } from '@/stores/nats'
import { useAuthStore } from '@/stores/auth'
import RecordTimestamps from '@/components/common/RecordTimestamps.vue'
import RecordPhoto from '@/components/common/RecordPhoto.vue'
import PhotoQuickAdd from '@/components/common/PhotoQuickAdd.vue'
import MetadataCard from '@/components/common/MetadataCard.vue'
import DangerZone from '@/components/common/DangerZone.vue'
import QrLabelModal from '@/components/common/QrLabelModal.vue'
import type { Location, LocationType, Thing } from '@/types/pocketbase'
import type { Column } from '@/components/ui/ResponsiveList.vue'
import BaseCard from '@/components/ui/BaseCard.vue'
import ResponsiveList from '@/components/ui/ResponsiveList.vue'
import ListPager from '@/components/ui/ListPager.vue'
import FloorPlanMap from '@/components/map/FloorPlanMap.vue'
import KvDashboard from '@/components/nats/KvDashboard.vue'
import { TWIN_BUCKET, TWIN_DESIRED_BUCKET } from '@/utils/twin'

const router = useRouter()
const route = useRoute()
const toast = useToast()
const { confirm } = useConfirm()

const uiStore = useUIStore()
const natsStore = useNatsStore()
const authStore = useAuthStore()
const { initMap, renderMarkers, updateTheme, invalidateSize, cleanup: cleanupMap } = useLeafletMap()

const location = ref<Location | null>(null)
const loading = ref(true)
const deleting = ref(false)
const showLabelModal = ref(false)
const mapContainerId = 'mini-map-container'
const activeTab = ref<'floorplan' | 'coordinates'>('floorplan')
const miniMapInitialized = ref(false)

// From the expanded type relation; no extra request.
const typeMetadataSchema = computed(
  () => (location.value?.expand?.type as LocationType | undefined)?.metadata_schema || null,
)

// A metadata edit is an inventory write, which members hold. Delete stays on
// decommissionInventory.
const canEditMetadata = computed(() => authStore.can.manageInventory)

// MetadataCard has already saved; patch locally instead of refetching the expands.
function onMetadataSaved(metadata: Record<string, any> | null) {
  if (location.value) location.value.metadata = metadata || undefined
}

const subLocSearch = ref('')
const {
  items: subLocations,
  page: subLocPage,
  totalPages: subLocTotalPages,
  totalItems: subLocTotalItems,
  loading: subLocLoading,
  load: loadSubLocs,
  nextPage: nextSubLocPage,
  prevPage: prevSubLocPage,
} = usePagination<Location>('locations', 5)

const thingSearch = ref('')
// Things in the rooms below, not only those placed directly here.
const includeSubLocations = ref(false)
const {
  items: things,
  page: thingPage,
  totalPages: thingTotalPages,
  totalItems: thingTotalItems,
  loading: thingLoading,
  load: loadThings,
  nextPage: nextThingPage,
  prevPage: prevThingPage,
} = usePagination<Thing>('things', 10)

const subLocColumns: Column<Location>[] = [
  { key: 'name', label: 'Name', mobileLabel: 'Name' },
  { key: 'expand.type.name', label: 'Type', mobileLabel: 'Type' },
  { key: 'code', width: '11rem', label: 'Code', mobileLabel: 'Code' },
]

const hasSubLocations = computed(() => subLocTotalItems.value > 0 || !!subLocSearch.value)

const thingColumns = computed<Column<Thing>[]>(() => [
  { key: 'name', label: 'Name', mobileLabel: 'Name' },
  { key: 'expand.type.name', label: 'Type', mobileLabel: 'Type' },
  // Every row says the same thing unless the list spans locations.
  ...(includeSubLocations.value
    ? [{ key: 'expand.location.name', label: 'Location', mobileLabel: 'Location' }]
    : []),
  { key: 'code', width: '11rem', label: 'Code', mobileLabel: 'Code' },
])

const breadcrumbs = computed(() => {
  const path: { id: string; name: string }[] = []
  if (!location.value) return path
  path.unshift({ id: location.value.id, name: location.value.name || 'Unnamed' })
  let current = location.value
  while (current.expand?.parent) {
    current = current.expand.parent as Location
    path.unshift({ id: current.id, name: current.name || 'Unnamed' })
  }
  return path
})

const subLocFilter = computed(() => {
  if (!location.value) return ''
  const id = location.value.id
  const q = subLocSearch.value.trim().toLowerCase()
  // pb.filter escapes q; interpolating it breaks on a typed quote.
  if (!q) return pb.filter('parent = {:id}', { id })
  return pb.filter('parent = {:id} && (name ~ {:q} || code ~ {:q})', { id, q })
})

const thingFilter = computed(() => {
  if (!location.value) return ''
  // The full path, from the root down with a slash at both ends, so it matches
  // this location and its descendants and nothing else.
  const scope = includeSubLocations.value && location.value.path
    ? pb.filter('location.path ~ {:path}', { path: location.value.path })
    : pb.filter('location = {:id}', { id: location.value.id })
  const q = thingSearch.value.trim().toLowerCase()
  if (!q) return scope
  return `${scope} && ${pb.filter('(name ~ {:q} || code ~ {:q})', { q })}`
})

// Pass this to every load, the pager buttons included, or page two differs.
const thingQuery = computed(() => ({
  filter: thingFilter.value,
  expand: 'type,location',
  sort: 'name',
}))

// All things here, unpaginated, for the floor plan
const allThingsForMap = ref<Thing[]>([])

async function loadData(id: string) {
  cleanupMap()
  miniMapInitialized.value = false
  loading.value = true

  try {
    location.value = await pb.collection('locations').getOne<Location>(id, {
      expand: 'type,parent.parent.parent.parent',
    })

    // Floorplan wins when both are set.
    if (location.value?.floorplan) activeTab.value = 'floorplan'
    else if (location.value?.coordinates) activeTab.value = 'coordinates'

    // Back to page one: the view is reused across locations, and the old page
    // may not exist here.
    subLocPage.value = 1
    thingPage.value = 1
    await Promise.all([
      refreshSubLocs(),
      refreshThings(),
      pb.collection('things').getFullList<Thing>({
        filter: `location = "${id}"`,
        fields: 'id,name,description,code,floorplan_position,expand.type.name,expand.location.id,expand.location.name',
        expand: 'type,location'
      }).then(res => allThingsForMap.value = res)
    ])

  } catch (err: any) {
    toast.error(err.message || 'Failed to load location')
    router.push('/locations')
    return
  } finally {
    loading.value = false
  }

}

// Lazy init: the detail region unmounts while `loading`, and Leaflet needs a
// mounted container in a visible panel.
watch([() => location.value, activeTab, loading], async ([loc, tab, isLoading]) => {
  if (isLoading || !loc?.coordinates?.lat || tab !== 'coordinates') return
  await nextTick()
  if (!miniMapInitialized.value) {
    initMap(mapContainerId, {
      isDarkMode: uiStore.theme === 'dark',
      center: { lat: loc.coordinates.lat, lon: loc.coordinates.lon },
      zoom: 15,
    })
    const typeName = (loc.expand?.type as { name?: string } | undefined)?.name || 'Unknown Type'
    renderMarkers([{
      id: loc.id,
      lat: loc.coordinates.lat,
      lon: loc.coordinates.lon,
      label: loc.name,
      popup: locationPopup(loc.id, loc.name ?? '', typeName, loc.description),
    }])
    miniMapInitialized.value = true
  } else {
    invalidateSize()
  }
}, { immediate: true })

// textContent, never a template string: Leaflet puts a string popup into
// innerHTML, and name and description are member-editable (XSS).
function locationPopup(id: string, name: string, typeName: string, description?: string): HTMLElement {
  const el = (tag: string, cls: string, text: string) => {
    const e = document.createElement(tag)
    e.className = cls
    e.textContent = text
    return e
  }
  const root = el('div', 'p-1', '')
  root.append(el('h3', 'font-bold text-sm', name), el('div', 'text-xs text-gray-500 mb-1', typeName))
  if (description) root.append(el('p', 'text-xs mb-2', description))
  const link = el('a', 'text-xs text-primary hover:underline', 'View Details') as HTMLAnchorElement
  link.href = `/locations/${encodeURIComponent(id)}`
  root.append(link)
  return root
}

async function refreshSubLocs() {
  await loadSubLocs({ filter: subLocFilter.value, expand: 'type', sort: 'name' })
}

async function refreshThings() {
  await loadThings(thingQuery.value)
}

/** A null position removes the thing from the plan. */
async function handleUpdatePosition({ id, position }: { id: string, position: { x: number, y: number } | null }) {
  try {
    const thing = allThingsForMap.value.find(t => t.id === id)
    if (!thing) return

    await pb.collection('things').update(id, { floorplan_position: position })
    thing.floorplan_position = position ?? undefined

    toast.success(position ? `${thing.name} position saved` : `${thing.name} removed from plan`)
  } catch (err: any) {
    toast.error('Failed to save position')
  }
}

function openNavigation() {
  if (!location.value?.coordinates) return
  const { lat, lon } = location.value.coordinates
  window.open(`https://www.google.com/maps/search/?api=1&query=${lat},${lon}`, '_blank')
}

async function handleDelete() {
  if (!location.value) return
  const confirmed = await confirm({
    title: 'Delete Location',
    message: `Are you sure you want to delete "${location.value.name}"?`,
    details: 'Sub-locations and things at this location will not be deleted.',
    confirmText: 'Delete',
    variant: 'danger',
    // Code is optional, so fall back to the name rather than lose the gate.
    requireText: location.value.code || location.value.name || undefined,
  })
  if (!confirmed) return

  deleting.value = true
  try {
    await pb.collection('locations').delete(location.value.id)
    toast.success('Location deleted')
    router.push('/locations')
  } catch (err: any) {
    toast.error(err.message)
  } finally {
    deleting.value = false
  }
}

let subLocTimeout: any
watch(subLocSearch, () => {
  clearTimeout(subLocTimeout)
  subLocTimeout = setTimeout(() => {
    subLocPage.value = 1
    refreshSubLocs()
  }, 300)
})

let thingTimeout: any
watch(thingSearch, () => {
  clearTimeout(thingTimeout)
  thingTimeout = setTimeout(() => {
    thingPage.value = 1
    refreshThings()
  }, 300)
})

watch(includeSubLocations, () => {
  thingPage.value = 1
  refreshThings()
})

watch(() => uiStore.theme, (newTheme) => updateTheme(newTheme === 'dark'))
watch(() => route.params.id, (newId) => { if (newId) loadData(newId as string) })

onMounted(() => loadData(route.params.id as string))
onUnmounted(() => cleanupMap())
</script>

<template>
  <div class="space-y-6">
    <div v-if="loading" class="flex justify-center p-12">
      <span class="loading loading-spinner loading-lg"></span>
    </div>
    
    <template v-else-if="location">
      <div class="flex flex-col gap-4">
        <div class="text-sm breadcrumbs">
          <ul>
            <li><router-link to="/locations">Locations</router-link></li>
            <li v-for="(crumb, index) in breadcrumbs" :key="crumb.id">
              <span v-if="index === breadcrumbs.length - 1" class="font-bold">{{ crumb.name }}</span>
              <router-link v-else :to="`/locations/${crumb.id}`">{{ crumb.name }}</router-link>
            </li>
          </ul>
        </div>

        <div class="flex flex-col sm:flex-row justify-between items-start gap-4">
          <div class="flex items-center gap-3">
            <h1 class="text-3xl font-bold break-words">{{ location.name || 'Unnamed' }}</h1>
            <span v-if="location.expand?.type" class="badge badge-lg badge-ghost">{{ location.expand.type.name }}</span>
          </div>
          <div class="flex gap-2 w-full sm:w-auto">
            <!-- No code, no label: the QR payload IS the code (ADR 0002). -->
            <button
              v-if="location.code"
              @click="showLabelModal = true"
              class="btn btn-outline flex-1 sm:flex-initial"
            >
              Label
            </button>
            <router-link
              v-if="canEditMetadata"
              :to="`/locations/${location.id}/edit`"
              class="btn btn-primary flex-1 sm:flex-initial"
            >
              Edit
            </router-link>
          </div>
        </div>
      </div>
      
      <div class="grid grid-cols-1 lg:grid-cols-12 gap-6 items-start">
        
        <div class="lg:col-span-5 flex flex-col gap-6">
          <BaseCard title="Basic Information">
            <!-- Photo column beside the fields; see ThingDetailView for the
                 layout and why it is wrapped in a div. -->
            <div class="flex flex-col sm:flex-row sm:items-start gap-5">
              <div v-if="location.photo" class="shrink-0 sm:order-last">
                <RecordPhoto
                  :record="location"
                  :filename="location.photo"
                  :alt="`Photo of ${location.name || 'this site'}`"
                />
              </div>
              <!-- The empty slot, only for someone who can fill it. -->
              <div v-else-if="canEditMetadata" class="shrink-0 sm:order-last">
                <PhotoQuickAdd
                  collection="locations"
                  :record-id="location.id"
                  hint="What the site looks like on arrival."
                  @saved="(f) => { if (location) location.photo = f }"
                />
              </div>

              <dl class="space-y-4 flex-1 min-w-0">
                <div>
                  <dt class="text-sm font-medium text-base-content/70">Description</dt>
                  <dd class="mt-1 text-sm">{{ location.description || '-' }}</dd>
                </div>
                <div class="grid grid-cols-2 gap-4">
                  <div>
                    <dt class="text-sm font-medium text-base-content/70">Code</dt>
                    <dd class="mt-1">
                      <code v-if="location.code" class="text-sm bg-base-200 px-2 py-0.5 rounded font-mono">{{ location.code }}</code>
                      <span v-else class="text-sm text-base-content/40">—</span>
                    </dd>
                  </div>
                  <div>
                    <dt class="text-sm font-medium text-base-content/70">Parent</dt>
                    <dd class="mt-1">
                      <router-link v-if="location.expand?.parent" :to="`/locations/${location.parent}`" class="link link-primary hover:no-underline flex items-center gap-1">
                        <MapPin :size="14" class="inline-block shrink-0" /> {{ location.expand.parent.name }}
                      </router-link>
                      <span v-else class="text-sm text-base-content/40">Root location</span>
                    </dd>
                  </div>
                </div>
                <!-- Server-computed (ADR 0004). Shown because dashboards filter on
                     it: location_path=~".*/CODE/.*" selects everything under here. -->
                <div v-if="location.path">
                  <dt class="text-sm font-medium text-base-content/70">Path</dt>
                  <dd class="mt-1">
                    <code class="text-sm bg-base-200 px-2 py-0.5 rounded font-mono break-all">{{ location.path }}</code>
                  </dd>
                </div>
              </dl>
            </div>

            <!-- Full width below the photo; see the measured note on ThingDetailView. -->
            <dl class="grid grid-cols-2 gap-4 mt-4">
              <!-- Updated too, so the record can be correlated with the activity feed. -->
              <RecordTimestamps :created="location.created" :updated="location.updated" />
            </dl>
          </BaseCard>

          <!-- Shown empty to a writer: that is how the first field gets added. -->
          <MetadataCard
            v-if="canEditMetadata || (location.metadata && Object.keys(location.metadata).length > 0)"
            collection="locations"
            :record-id="location.id"
            :model-value="location.metadata || null"
            :schema="typeMetadataSchema"
            :can-edit="canEditMetadata"
            @saved="onMetadataSaved"
          />

        </div>

        <div class="lg:col-span-7 flex flex-col gap-6">
          <BaseCard class="flex flex-col h-full min-h-[550px]" :no-padding="true">
            <!-- px-8 pt-8 matches .card-body so the title aligns with the card
                 beside it. pb-4 stays: the tabs' -mb-[17px] is measured against it. -->
            <div class="px-8 pt-8 pb-4 border-b border-base-300 flex justify-between items-center bg-base-200/30 gap-3">
              <!-- Tabs when both exist; static label otherwise -->
              <div v-if="location.floorplan && location.coordinates" role="tablist" class="tabs tabs-bordered -mb-[17px]">
                <a
                  role="tab"
                  class="tab text-xs sm:text-sm"
                  :class="{ 'tab-active font-bold': activeTab === 'floorplan' }"
                  @click="activeTab = 'floorplan'"
                ><ImageIcon :size="16" class="inline-block shrink-0" /> Floor Plan</a>
                <a
                  role="tab"
                  class="tab text-xs sm:text-sm"
                  :class="{ 'tab-active font-bold': activeTab === 'coordinates' }"
                  @click="activeTab = 'coordinates'"
                ><MapPin :size="16" class="inline-block shrink-0" /> Geo Map</a>
              </div>
              <h2 v-else class="card-title">
                {{ location.floorplan ? 'Floor Plan' : location.coordinates ? 'Geo Location' : 'Location' }}
              </h2>
            </div>

            <!-- Overlay controls and drawers live inside FloorPlanMap -->
            <div v-show="location.floorplan && activeTab === 'floorplan'" class="flex-grow flex flex-col">
              <FloorPlanMap
                v-if="location.floorplan"
                :location="location"
                :things="allThingsForMap"
                :can-edit="canEditMetadata"
                @update-position="handleUpdatePosition"
              />
            </div>

            <div v-show="location.coordinates && activeTab === 'coordinates'" class="p-4 flex-grow flex flex-col gap-4">
              <div v-if="location.coordinates" class="grid grid-cols-2 gap-2 text-center">
                <div class="bg-base-200 rounded p-2">
                  <span class="block text-[10px] uppercase text-base-content/50 font-bold">Latitude</span>
                  <span class="font-mono text-xs">{{ location.coordinates.lat }}</span>
                </div>
                <div class="bg-base-200 rounded p-2">
                  <span class="block text-[10px] uppercase text-base-content/50 font-bold">Longitude</span>
                  <span class="font-mono text-xs">{{ location.coordinates.lon }}</span>
                </div>
              </div>
              <div class="flex-grow min-h-[300px] w-full rounded-lg relative z-0 border border-base-300 overflow-hidden">
                <div :id="mapContainerId" class="absolute inset-0 rounded-lg"></div>
                <div v-if="location.coordinates" class="absolute top-[10px] right-[10px] z-[400]">
                  <button
                    @click="openNavigation"
                    class="btn btn-sm bg-base-100 border-base-300 shadow-sm hover:bg-base-200 gap-1"
                    title="Open in Google Maps"
                  >
                    <Navigation :size="16" class="inline-block shrink-0" /> <span class="hidden sm:inline">Navigate</span>
                  </button>
                </div>
              </div>
            </div>

            <div v-if="!location.floorplan && !location.coordinates" class="flex-grow flex flex-col items-center justify-center p-8 text-center">
              <MapIcon :size="48" :stroke-width="1.5" class="mx-auto text-base-content/30 mb-4" />
              <h3 class="font-bold opacity-60">No Map or Floor Plan</h3>
              <p class="text-sm opacity-50 mb-4 max-w-sm">
                {{ canEditMetadata
                  ? 'Add geographic coordinates or upload a floor plan image to visualize this location.'
                  : 'This location has no coordinates or floor plan.' }}
              </p>
              <router-link v-if="canEditMetadata" :to="`/locations/${location.id}/edit`" class="btn btn-sm btn-primary">
                Edit Location
              </router-link>
            </div>
          </BaseCard>
        </div>
      </div>

      <div class="space-y-6">
        
        <BaseCard :no-padding="true" v-if="subLocations.length > 0 || subLocSearch || subLocLoading">
          <template #header>
            <div class="flex justify-between items-center mb-2">
              <h2 class="card-title">Sub-Locations</h2>
              <input 
                v-model="subLocSearch"
                type="text"
                placeholder="Search..."
                class="input input-xs input-bordered w-32 md:w-48"
              />
            </div>
          </template>

          <ResponsiveList 
            :items="subLocations" 
            :columns="subLocColumns" 
            :loading="subLocLoading"
            @row-click="(i) => router.push(`/locations/${i.id}`)" 
          />

          <ListPager
            v-if="subLocTotalItems > 0"
            :page="subLocPage"
            :total-pages="subLocTotalPages"
            :shown="subLocations.length"
            :total="subLocTotalItems"
            noun="sub-locations"
            :loading="subLocLoading"
            @prev="prevSubLocPage({ filter: subLocFilter, expand: 'type', sort: 'name' })"
            @next="nextSubLocPage({ filter: subLocFilter, expand: 'type', sort: 'name' })"
          />
        </BaseCard>

        <BaseCard :no-padding="true" v-if="things.length > 0 || thingSearch || thingLoading || hasSubLocations">
          <template #header>
            <div class="flex flex-wrap justify-between items-center gap-2 mb-2">
              <h2 class="card-title">Associated Things</h2>
              <div class="flex flex-wrap items-center gap-3">
                <label v-if="hasSubLocations && location.path" class="flex items-center gap-2 text-sm cursor-pointer">
                  <input v-model="includeSubLocations" type="checkbox" class="toggle toggle-sm toggle-primary" />
                  Include sub-locations
                </label>
                <input
                  v-model="thingSearch"
                  type="text"
                  placeholder="Search..."
                  class="input input-xs input-bordered w-32 md:w-48"
                />
              </div>
            </div>
          </template>

          <ResponsiveList 
            :items="things" 
            :columns="thingColumns" 
            :loading="thingLoading"
            @row-click="(i) => router.push(`/things/${i.id}`)"
          >
            <template #cell-code="{ item }"><code class="text-xs font-mono">{{ item.code || '-' }}</code></template>
          </ResponsiveList>

          <ListPager
            v-if="thingTotalItems > 0"
            :page="thingPage"
            :total-pages="thingTotalPages"
            :shown="things.length"
            :total="thingTotalItems"
            noun="things"
            :loading="thingLoading"
            @prev="prevThingPage(thingQuery)"
            @next="nextThingPage(thingQuery)"
          />
        </BaseCard>

        <template v-if="location.code">
          <div v-if="natsStore.isConnected" class="mt-6">
            <KvDashboard
              :key="location.code"
              title="Live State"
              :bucket="TWIN_BUCKET"
              :desired-bucket="TWIN_DESIRED_BUCKET"
              :base-key="`location.${location.code}`"
            />
          </div>
          <div v-else class="alert shadow-sm border border-base-300 bg-base-100">
            <svg xmlns="http://www.w3.org/2000/svg" fill="none" viewBox="0 0 24 24" class="stroke-info shrink-0 w-6 h-6"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M13 16h-1v-4h-1m1-4h.01M21 12a9 9 0 11-18 0 9 9 0 0118 0z"></path></svg>
            <div class="text-xs">
              <div class="font-bold">Live State Offline</div>
              <span class="text-base-content/70">Connect to NATS in <router-link to="/settings" class="link">Settings</router-link> to view live data for this location.</span>
            </div>
          </div>
        </template>

      </div>

      <!-- decommissionInventory, matching locations.deleteRule. -->
      <DangerZone v-if="authStore.can.decommissionInventory">
        <button @click="handleDelete" class="btn btn-error" :disabled="deleting">
          Delete Location
        </button>
      </DangerZone>

      <QrLabelModal
        v-if="showLabelModal"
        :records="[{ code: location.code || '', name: location.name || '', kind: 'location' }]"
        @close="showLabelModal = false"
      />
    </template>
  </div>
</template>

<style scoped>
/* Invert floorplan colours in dark mode */
:deep([data-theme='dark']) .leaflet-image-layer {
  filter: invert(0.9) hue-rotate(180deg) brightness(0.8) contrast(1.2);
}
/* Highlight the floor-plan marker for the selected thing (mirrors the map-viz views) */
:deep(.marker-selected) {
  filter: hue-rotate(180deg) saturate(1.5) drop-shadow(0 0 8px rgba(116, 128, 255, 0.8));
}
</style>
