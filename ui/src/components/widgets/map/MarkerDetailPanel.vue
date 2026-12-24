<template>
  <div class="marker-detail-panel" :class="{ 'is-mobile': isMobile }">
    <div class="panel-header">
      <div class="header-content">
        <MapPin class="marker-icon" :size="20" aria-hidden="true" />
        <h3 class="marker-label">{{ marker.label }}</h3>
      </div>
      <button class="close-btn touch-target" @click="$emit('close')" title="Close panel">
        ✕
      </button>
    </div>
    
    <div class="panel-body">
      <div v-if="marker.items.length === 0" class="empty-items">
        <Inbox class="empty-icon" :size="32" :stroke-width="1.5" aria-hidden="true" />
        <span class="empty-text">No items configured</span>
      </div>
      
      <div v-else class="items-list">
        <template v-for="item in marker.items" :key="item.id">
          <MarkerItemPublish 
            v-if="item.type === 'publish'"
            :item="item"
            @response="handleResponse"
          />
          
          <MarkerItemSwitch 
            v-else-if="item.type === 'switch'"
            :item="item"
          />
          
          <MarkerItemText 
            v-else-if="item.type === 'text'"
            :item="item"
          />
          
          <MarkerItemKv 
            v-else-if="item.type === 'kv'"
            :item="item"
          />

          <MarkerItemSlider
            v-else-if="item.type === 'slider'"
            :item="item"
          />

          <MarkerItemGauge
            v-else-if="item.type === 'gauge'"
            :item="item"
          />
        </template>
      </div>
    </div>
    
    <!-- Footer: whatever locates this marker. A caller whose positions mean
         nothing to a reader (the floor plan's image pixels) passes its own line. -->
    <div class="panel-footer">
      <template v-if="footer">
        <span class="footer-label">{{ footer.label }}</span>
        <span class="footer-value mono">{{ footer.value }}</span>
      </template>
      <template v-else-if="marker.positionConfig?.mode === 'dynamic'">
        <span class="footer-label">Subject:</span>
        <span class="footer-value mono">{{ marker.positionConfig.subject }}</span>
      </template>
      <template v-else>
        <span class="footer-label">Location:</span>
        <span class="footer-value mono">
          {{ marker.lat.toFixed(5) }}, {{ marker.lon.toFixed(5) }}
        </span>
      </template>
    </div>
    
    <ResponseModal
      v-model="responseModal.show"
      :title="responseModal.title"
      :status="responseModal.status"
      :data="responseModal.data"
      :latency="responseModal.latency"
      :count="responseModal.count"
    />
  </div>
</template>

<script setup lang="ts">
import { Inbox, MapPin } from '@lucide/vue'
import { ref } from 'vue'
import MarkerItemPublish from './MarkerItemPublish.vue'
import MarkerItemSwitch from './MarkerItemSwitch.vue'
import MarkerItemText from './MarkerItemText.vue'
import MarkerItemKv from './MarkerItemKv.vue'
import MarkerItemSlider from './MarkerItemSlider.vue'
import MarkerItemGauge from './MarkerItemGauge.vue'
import ResponseModal from '@/components/common/ResponseModal.vue'
import type { MapMarker } from '@/types/dashboard'

/** A 280px right sidebar on desktop, a full overlay covering the map on mobile. */

defineProps<{
  marker: MapMarker
  isMobile: boolean
  /** Replaces the coordinate line in the footer. Absent keeps the map's own. */
  footer?: { label: string; value: string } | null
}>()

defineEmits<{
  close: []
}>()

const responseModal = ref({
  show: false,
  title: 'Response',
  status: 'success' as 'success' | 'error',
  data: '',
  latency: 0 as number | undefined,
  count: undefined as number | undefined,
})

function handleResponse(response: { success: boolean; data: string; latency?: number; count?: number }) {
  responseModal.value = {
    show: true,
    title: response.success ? 'Response' : 'Request Failed',
    status: response.success ? 'success' : 'error',
    data: response.data,
    latency: response.latency,
    count: response.count,
  }
}
</script>

<style scoped>
/* Desktop: Right sidebar */
.marker-detail-panel {
  position: absolute;
  right: 0;
  top: 0;
  bottom: 0;
  width: 280px;
  background: var(--panel);
  border-left: 1px solid var(--border);
  display: flex;
  flex-direction: column;
  z-index: 10;
  box-shadow: -4px 0 12px rgba(0, 0, 0, 0.2);
}

/* Mobile: Full overlay */
.marker-detail-panel.is-mobile {
  right: 0;
  left: 0;
  top: 0;
  bottom: 0;
  width: 100%;
  border-left: none;
  border-radius: 0;
  box-shadow: none;
}

.panel-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 16px;
  border-bottom: 1px solid var(--border);
  background: rgba(0, 0, 0, 0.1);
  flex-shrink: 0;
}

.header-content {
  display: flex;
  align-items: center;
  gap: 10px;
  min-width: 0;
}

.marker-icon {
  font-size: 20px;
  flex-shrink: 0;
}

.marker-label {
  margin: 0;
  font-size: 16px;
  font-weight: 600;
  color: var(--text);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.close-btn {
  background: rgba(255, 255, 255, 0.1);
  border: none;
  color: var(--muted);
  font-size: 18px;
  width: 32px;
  height: 32px;
  border-radius: 6px;
  cursor: pointer;
  display: flex;
  align-items: center;
  justify-content: center;
  transition: all 0.2s;
  flex-shrink: 0;
}

.close-btn:hover {
  background: rgba(255, 255, 255, 0.15);
  color: var(--text);
}

.panel-body {
  flex: 1;
  overflow-y: auto;
  padding: 12px;
}

.empty-items {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 8px;
  padding: 32px 16px;
  color: var(--muted);
  text-align: center;
}

.empty-icon {
  font-size: 32px;
  opacity: 0.5;
}

.empty-text {
  font-size: 14px;
}

.items-list {
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.panel-footer {
  padding: 12px 16px;
  border-top: 1px solid var(--border);
  background: rgba(0, 0, 0, 0.05);
  display: flex;
  align-items: center;
  gap: 8px;
  flex-shrink: 0;
}

.footer-label {
  font-size: 11px;
  color: var(--muted);
  text-transform: uppercase;
  letter-spacing: 0.5px;
}

.footer-value {
  font-size: 12px;
  color: var(--text);
}

.footer-value.mono {
  font-family: var(--mono);
}
</style>
