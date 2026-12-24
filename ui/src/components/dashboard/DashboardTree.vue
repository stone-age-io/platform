<template>
  <div class="dashboard-tree">
    <div v-for="(content, folderName) in folders" :key="folderName" class="tree-folder">
      <div 
        class="folder-header" 
        @click="toggleFolder(folderName)"
        :class="{ 'is-open': openFolders[folderName] }"
        :title="folderName"
      >
        <span class="folder-chevron">{{ openFolders[folderName] ? '▼' : '▶' }}</span>
        <component :is="openFolders[folderName] ? FolderOpen : Folder" class="folder-icon" :size="18" aria-hidden="true" />
        <span class="folder-name truncate">{{ folderName }}</span>
      </div>
      
      <div v-if="openFolders[folderName]" class="folder-content">
        <DashboardTree 
          v-if="hasSubfolders(content)"
          :structure="content"
          :active-id="activeId"
          @select="$emit('select', $event)"
          @rename="$emit('rename', $event)"
          @delete="$emit('delete', $event)"
          @duplicate="$emit('duplicate', $event)"
          @export="$emit('export', $event)"
        />
      </div>
    </div>

    <div v-for="item in items" :key="item.key" class="tree-item">
      <div 
        class="dashboard-item"
        :class="{ 'is-active': item.key === activeId }"
        @click="$emit('select', item.key)"
        :title="item.name"
      >
        <span class="item-icon">
          <House v-if="isStartup(item.key)" :size="18" aria-label="Startup dashboard" />
          <LayoutDashboard v-else :size="18" aria-hidden="true" />
        </span>
        
        <!-- flex-1 + min-width: 0 allows the name to truncate without pushing actions off-screen -->
        <span class="item-name flex-1 truncate">{{ item.name }}</span>
        
        <DashboardMenu
          @startup="dashboardStore.setStartupDashboard(item.key, 'kv')"
          @rename="$emit('rename', item.key)"
          @duplicate="$emit('duplicate', item.key)"
          @export="$emit('export', item.key)"
          @delete="$emit('delete', item.key)"
        />
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { Folder, FolderOpen, House, LayoutDashboard } from '@lucide/vue'
import { computed, ref, watch } from 'vue'
import DashboardMenu from './DashboardMenu.vue'
import { useDashboardStore } from '@/stores/dashboard'

interface TreeStructure {
  [key: string]: TreeStructure | string // string is the leaf (key)
}

const props = defineProps<{
  structure: TreeStructure
  activeId: string | null
}>()

defineEmits<{
  select: [key: string]
  rename: [key: string]
  delete: [key: string]
  duplicate: [key: string]
  export: [key: string]
}>()

const dashboardStore = useDashboardStore()
const openFolders = ref<Record<string, boolean>>({})

const items = computed(() => {
  const result: { name: string; key: string }[] = []
  for (const [key, value] of Object.entries(props.structure)) {
    if (typeof value === 'string') {
      // The dashboard's own name; the key's last segment only if it has none.
      result.push({ name: dashboardStore.remoteNames[value] || key, key: value })
    }
  }
  return result.sort((a, b) => a.name.localeCompare(b.name))
})

const folders = computed(() => {
  const result: Record<string, TreeStructure> = {}
  for (const [key, value] of Object.entries(props.structure)) {
    if (typeof value !== 'string') {
      result[key] = value
    }
  }
  return result
})

function toggleFolder(name: string) {
  openFolders.value[name] = !openFolders.value[name]
}

function hasSubfolders(content: any): boolean {
  return typeof content === 'object' && content !== null
}

function isStartup(key: string): boolean {
  return dashboardStore.startupDashboard?.id === key && 
         dashboardStore.startupDashboard?.storage === 'kv'
}

// --- Auto-Expand Logic ---
function containsKey(item: TreeStructure | string, targetKey: string): boolean {
  if (typeof item === 'string') {
    return item === targetKey
  }
  return Object.values(item).some(child => containsKey(child, targetKey))
}

watch([() => props.activeId, folders], ([newId, currentFolders]) => {
  if (!newId) return
  
  for (const [folderName, content] of Object.entries(currentFolders)) {
    if (containsKey(content, newId)) {
      openFolders.value[folderName] = true
    }
  }
}, { immediate: true })
</script>

<style scoped>
.dashboard-tree {
  display: flex;
  flex-direction: column;
  gap: 2px;
}

.folder-header, .dashboard-item {
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 10px 8px; /* touch target */
  border-radius: 6px;
  cursor: pointer;
  transition: all 0.2s;
  color: var(--text);
  font-size: 14px;
  user-select: none;
  border: 1px solid transparent;
}

.folder-header:hover, .dashboard-item:hover {
  background: rgba(255, 255, 255, 0.05);
}

.dashboard-item.is-active {
  background: var(--color-info-bg);
  color: var(--color-info);
  font-weight: 600;
  border-color: var(--color-info-border);
}

.folder-chevron {
  font-size: 9px;
  width: 14px;
  text-align: center;
  color: var(--muted);
  flex-shrink: 0;
}

.folder-icon, .item-icon {
  font-size: 18px;
  flex-shrink: 0;
  opacity: 0.8;
  width: 20px;
  text-align: center;
}

.item-name {
  min-width: 0; /* Essential for truncate to work inside flexbox */
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.folder-content {
  padding-left: 10px;
  border-left: 1px solid var(--border);
  margin-left: 14px;
  margin-top: 2px;
  display: flex;
  flex-direction: column;
  gap: 2px;
}
</style>
