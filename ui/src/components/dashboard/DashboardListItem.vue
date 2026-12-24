<template>
  <div 
    class="dashboard-item"
    :class="{ 'is-active': isActive }"
    @click="$emit('select')"
    :title="dashboard.name"
  >
    <div class="item-content">
      <div class="item-icon">
        <House v-if="isStartup" :size="18" aria-label="Startup dashboard" />
        <LayoutDashboard v-else :size="18" aria-hidden="true" />
      </div>
      
      <div class="item-info">
        <div class="item-name">{{ dashboard.name }}</div>
        <div class="item-meta">
          {{ dashboard.widgets.length }} widget{{ dashboard.widgets.length !== 1 ? 's' : '' }}
        </div>
      </div>
      
      <DashboardMenu
        :can-share="dashboardStore.enableSharedDashboards && natsStore.isConnected"
        @startup="dashboardStore.setStartupDashboard(dashboard.id, 'local')"
        @share="$emit('share')"
        @rename="$emit('rename')"
        @duplicate="$emit('duplicate')"
        @export="$emit('export')"
        @delete="$emit('delete')"
      />
    </div>
  </div>
</template>

<script setup lang="ts">
import { House, LayoutDashboard } from '@lucide/vue'
import { computed } from 'vue'
import DashboardMenu from './DashboardMenu.vue'
import type { Dashboard } from '@/types/dashboard'
import { useDashboardStore } from '@/stores/dashboard'
import { useNatsStore } from '@/stores/nats'

const props = defineProps<{
  dashboard: Dashboard
  isActive: boolean
}>()

defineEmits<{
  select: []
  rename: []
  duplicate: []
  export: []
  delete: []
  share: []
}>()

const dashboardStore = useDashboardStore()
const natsStore = useNatsStore()

const isStartup = computed(() => {
  return dashboardStore.startupDashboard?.id === props.dashboard.id && 
         dashboardStore.startupDashboard?.storage === 'local'
})
</script>

<style scoped>
.dashboard-item {
  padding: 12px;
  border-radius: 6px;
  cursor: pointer;
  transition: all 0.2s;
  border: 2px solid transparent;
  background: transparent;
}

.dashboard-item:hover {
  background: rgba(255, 255, 255, 0.05);
}

.dashboard-item.is-active {
  background: var(--color-info-bg);
  border-color: var(--color-accent);
}

.item-content {
  display: flex;
  align-items: center;
  gap: 12px;
}

.item-icon {
  font-size: 24px;
  line-height: 1;
  flex-shrink: 0;
  width: 24px;
  text-align: center;
}

.item-info {
  flex: 1;
  min-width: 0;
  overflow: hidden;
}

.item-name {
  font-size: 14px;
  font-weight: 500;
  color: var(--text);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
  margin-bottom: 4px;
}

.item-meta {
  font-size: 12px;
  color: var(--muted);
}
</style>
