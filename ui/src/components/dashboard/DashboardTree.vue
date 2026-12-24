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
        
        <div class="item-actions" @click.stop>
          <button 
            class="action-btn touch-target"
            :class="{ 'is-open': activeMenuId === item.key }"
            @click="toggleMenu(item.key)"
            title="Actions"
          >
            ⋮
          </button>
          
          <div v-if="activeMenuId === item.key" class="action-menu">
            <button class="menu-item" @click="handleSetStartup(item.key)">
              <House class="menu-icon" :size="16" aria-hidden="true" />
              <span class="menu-text">Set as Startup</span>
            </button>
            
            <div class="menu-divider"></div>

            <button class="menu-item" @click="handleRename(item.key)">
              <Pencil class="menu-icon" :size="16" aria-hidden="true" />
              <span class="menu-text">Rename</span>
            </button>
            <button class="menu-item" @click="handleDuplicate(item.key)">
              <Copy class="menu-icon" :size="16" aria-hidden="true" />
              <span class="menu-text">Duplicate</span>
            </button>
            <button class="menu-item" @click="handleExport(item.key)">
              <FileDown class="menu-icon" :size="16" aria-hidden="true" />
              <span class="menu-text">Export</span>
            </button>
            
            <div class="menu-divider"></div>
            
            <button class="menu-item danger" @click="handleDelete(item.key)">
              <Trash2 class="menu-icon" :size="16" aria-hidden="true" />
              <span class="menu-text">Delete</span>
            </button>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { Copy, FileDown, Folder, FolderOpen, House, LayoutDashboard, Pencil, Trash2 } from '@lucide/vue'
import { computed, ref, onMounted, onUnmounted, watch } from 'vue'
import { useDashboardStore } from '@/stores/dashboard'

interface TreeStructure {
  [key: string]: TreeStructure | string // string is the leaf (key)
}

const props = defineProps<{
  structure: TreeStructure
  activeId: string | null
}>()

const emit = defineEmits<{
  select: [key: string]
  rename: [key: string]
  delete: [key: string]
  duplicate: [key: string]
  export: [key: string]
}>()

const dashboardStore = useDashboardStore()
const openFolders = ref<Record<string, boolean>>({})
const activeMenuId = ref<string | null>(null)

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

function toggleMenu(key: string) {
  activeMenuId.value = activeMenuId.value === key ? null : key
}

function handleSetStartup(key: string) {
  dashboardStore.setStartupDashboard(key, 'kv')
  activeMenuId.value = null
}

function handleRename(key: string) {
  activeMenuId.value = null
  emit('rename', key)
}

function handleDuplicate(key: string) {
  activeMenuId.value = null
  emit('duplicate', key)
}

function handleExport(key: string) {
  activeMenuId.value = null
  emit('export', key)
}

function handleDelete(key: string) {
  activeMenuId.value = null
  emit('delete', key)
}

function handleClickOutside(event: MouseEvent) {
  if (activeMenuId.value) {
    const target = event.target as HTMLElement
    if (!target.closest('.item-actions')) {
      activeMenuId.value = null
    }
  }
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

onMounted(() => {
  document.addEventListener('click', handleClickOutside)
})

onUnmounted(() => {
  document.removeEventListener('click', handleClickOutside)
})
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

.item-actions {
  position: relative;
  flex-shrink: 0;
  display: flex;
  align-items: center;
}

.action-btn {
  /* Always visible, not hidden until hover: a hidden button is undiscoverable. */
  opacity: 0.4; 
  background: none;
  border: none;
  color: var(--muted);
  cursor: pointer;
  font-size: 18px;
  width: 30px;
  height: 30px;
  display: flex;
  align-items: center;
  justify-content: center;
  transition: all 0.2s;
  border-radius: 4px;
}

/* More visible on hover or when open */
.dashboard-item:hover .action-btn,
.action-btn.is-open {
  opacity: 1;
  color: var(--text);
  background: rgba(255, 255, 255, 0.1);
}

/* Mobile: Default to higher visibility since there is no hover */
@media (max-width: 1024px) {
  .action-btn {
    opacity: 0.6;
  }
}

.action-menu {
  position: absolute;
  top: 100%;
  right: 0;
  margin-top: 4px;
  background: var(--panel);
  border: 1px solid var(--border);
  border-radius: 6px;
  box-shadow: 0 10px 30px rgba(0, 0, 0, 0.5);
  min-width: 180px;
  z-index: 100;
  animation: slideDown 0.15s ease-out;
}

@keyframes slideDown {
  from { opacity: 0; transform: translateY(-4px); }
  to { opacity: 1; transform: translateY(0); }
}

.menu-item {
  width: 100%;
  display: flex;
  align-items: center;
  gap: 12px;
  padding: 12px 14px; /* Big tap target */
  background: transparent;
  border: none;
  cursor: pointer;
  color: var(--text);
  font-size: 13px;
  transition: all 0.15s;
  text-align: left;
}

.menu-item:hover {
  background: rgba(255, 255, 255, 0.1);
}

.menu-item.danger {
  color: var(--color-error);
}

.menu-item.danger:hover {
  background: var(--color-error-bg);
}

.menu-icon {
  font-size: 14px;
  line-height: 1;
  width: 16px;
  text-align: center;
}

.menu-divider {
  height: 1px;
  background: var(--border);
  margin: 4px 0;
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
