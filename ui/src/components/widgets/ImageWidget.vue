<template>
  <div class="image-widget">
    <WidgetStateOverlay
      v-if="problem"
      state="error"
      :message="problem"
    />
    <WidgetStateOverlay
      v-else-if="!url"
      state="empty"
      :icon="Camera"
      message="Waiting for a picture..."
    />
    <template v-else>
      <img
        :src="url"
        :alt="config.title"
        :class="{ 'is-stale': isStale }"
        @error="broken = true"
      />
      <div v-if="isStale" class="stale-badge">
        <TriangleAlert :size="14" aria-hidden="true" />
        Stale: {{ age }}
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
// Draws the newest message on a subject as a picture. The payload is the image
// file itself: useWidgetOperations asks for this widget's bytes undecoded and
// keeps only the latest one.

import { computed, onUnmounted, ref, watch } from 'vue'
import { Camera, TriangleAlert } from '@lucide/vue'
import { useNow } from '@vueuse/core'
import WidgetStateOverlay from '@/components/dashboard/WidgetStateOverlay.vue'
import { useWidgetDataStore } from '@/stores/widgetData'
import { formatAge } from '@/utils/format'
import type { WidgetConfigOf } from '@/types/dashboard'

const props = defineProps<{
  config: WidgetConfigOf<'image'>
  layoutMode?: 'standard' | 'card'
  isFullscreen?: boolean
}>()

const dataStore = useWidgetDataStore()

const latest = computed(() => {
  const buffer = dataStore.getBuffer(props.config.id)
  return buffer[buffer.length - 1]
})

// An object URL holds its picture in memory until it is revoked, and a wall
// screen takes one every few seconds for months.
const url = ref<string | null>(null)
const broken = ref(false)

function release() {
  if (url.value) URL.revokeObjectURL(url.value)
  url.value = null
}

watch(latest, (msg) => {
  release()
  broken.value = false
  if (msg?.value instanceof Uint8Array) {
    // The browser reads the real format from the bytes, so one type does for all.
    url.value = URL.createObjectURL(new Blob([msg.value as Uint8Array<ArrayBuffer>], { type: 'image/jpeg' }))
  }
}, { immediate: true })

onUnmounted(release)

const problem = computed(() => {
  if (broken.value) return 'The latest message is not a picture'
  // A failed JetStream subscription delivers its error as a message.
  return latest.value?.raw?.error ?? null
})

const now = useNow({ interval: 1000 })
const ageMs = computed(() => latest.value ? now.value.getTime() - latest.value.timestamp : 0)
const age = computed(() => formatAge(ageMs.value))
const isStale = computed(() => {
  const limit = props.config.imageConfig?.stalenessThreshold ?? 30000
  return limit > 0 && ageMs.value > limit
})
</script>

<style scoped>
.image-widget {
  position: relative;
  width: 100%;
  height: 100%;
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 8px;
  background: var(--widget-bg);
}

img {
  width: 100%;
  height: 100%;
  object-fit: contain;
}

img.is-stale {
  filter: grayscale(1);
  opacity: 0.5;
}

.stale-badge {
  position: absolute;
  top: 12px;
  left: 12px;
  display: flex;
  align-items: center;
  gap: 4px;
  padding: 4px 8px;
  border-radius: 4px;
  /* Fixed colours: it sits on a picture, not on the theme. */
  background: rgba(0, 0, 0, 0.75);
  color: #fbbf24;
  font-size: 12px;
  font-weight: 600;
}
</style>
