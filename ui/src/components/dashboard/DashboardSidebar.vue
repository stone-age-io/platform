<template>
  <div class="sidebar-container">
    <aside class="sidebar">
      <div class="sidebar-header">
        <h2 class="sidebar-title">Dashboards</h2>
        <button 
          class="close-btn touch-target"
          @click="closeSidebar"
          title="Close sidebar"
        >
          ✕
        </button>
      </div>
      
      <div v-if="dashboardStore.enableSharedDashboards" class="storage-tabs">
        <button 
          class="tab-btn touch-target" 
          :class="{ active: activeTab === 'local' }"
          @click="activeTab = 'local'"
        >
          Local
        </button>
        <button 
          class="tab-btn touch-target" 
          :class="{ active: activeTab === 'shared' }"
          @click="activeTab = 'shared'"
        >
          Shared
        </button>
      </div>
      
      <div class="sidebar-body">
        <template v-if="activeTab === 'local'">
          <div v-if="dashboards.length === 0" class="empty-state">
            <LayoutDashboard class="empty-icon" :size="48" :stroke-width="1.25" aria-hidden="true" />
            <div class="empty-text">No local dashboards</div>
          </div>
          
          <div v-else class="dashboard-list">
            <DashboardListItem
              v-for="dashboard in dashboards"
              :key="dashboard.id"
              :dashboard="dashboard"
              :is-active="dashboard.id === activeDashboardId"
              @select="selectDashboard(dashboard)"
              @rename="startRename(dashboard.id)"
              @duplicate="startDuplicateLocal(dashboard.id)"
              @export="exportDashboard(dashboard.id)"
              @delete="confirmDelete(dashboard.id, 'local')"
              @share="handleShare(dashboard.id)"
            />
          </div>
        </template>

        <template v-if="activeTab === 'shared'">
          <div v-if="!natsStore.isConnected" class="empty-state">
            <Plug class="empty-icon" :size="48" :stroke-width="1.25" aria-hidden="true" />
            <div class="empty-text">Connect to NATS to view shared dashboards</div>
          </div>
          
          <div v-else-if="remoteKeys.length === 0" class="empty-state">
            <Cloud class="empty-icon" :size="48" :stroke-width="1.25" aria-hidden="true" />
            <div class="empty-text">No shared dashboards found</div>
            <div class="empty-subtext">Bucket: {{ dashboardStore.kvBucketName }}</div>
          </div>
          
          <div v-else class="dashboard-tree-container">
            <DashboardTree 
              :structure="remoteTree"
              :active-id="activeDashboardId"
              @select="selectRemoteDashboard"
              @rename="startRemoteRename"
              @delete="confirmDelete($event, 'remote')"
              @duplicate="handleRemoteDuplicate"
              @export="handleRemoteExport"
            />
          </div>
        </template>
      </div>
      
      <div class="sidebar-footer">
        <div v-if="activeTab === 'local'" class="storage-indicator" :class="storageClass">
          <div class="storage-bar-bg">
            <div 
              class="storage-bar-fill"
              :style="{ width: storagePercent + '%' }"
            />
          </div>
          <div class="storage-text">
            {{ storageKB }} KB / 5 MB
          </div>
        </div>
        
        <div class="action-buttons">
          <button 
            class="btn-action btn-new touch-target"
            @click="createNewDashboard"
          >
            <span class="btn-icon">+</span>
            <span class="btn-text">New {{ activeTab === 'local' ? 'Local' : 'Shared' }}</span>
          </button>
          
          <template v-if="activeTab === 'local'">
            <button 
              class="btn-action touch-target"
              @click="openImport"
            >
              <FileUp class="btn-icon" :size="16" aria-hidden="true" />
              <span class="btn-text">Import</span>
            </button>
            
            <button 
              class="btn-action touch-target"
              :disabled="dashboards.length === 0"
              @click="exportAllDashboards"
            >
              <FileDown class="btn-icon" :size="16" aria-hidden="true" />
              <span class="btn-text">Export All</span>
            </button>
          </template>
          
          <template v-if="activeTab === 'shared'">
             <button 
              class="btn-action touch-target"
              @click="dashboardStore.refreshRemoteKeys()"
              :disabled="!natsStore.isConnected"
            >
              <RefreshCw class="btn-icon" :size="16" aria-hidden="true" />
              <span class="btn-text">Refresh</span>
            </button>
          </template>
        </div>
      </div>
    </aside>
    
    <!-- New, Rename and Duplicate for a local dashboard; Rename for a shared one -->
    <SidebarDialog v-if="nameDialog" :title="nameDialog.title" :submit-text="nameDialog.submitText" @submit="submitName" @close="nameDialog = null">
      <input v-model="nameDialog.name" type="text" required autofocus class="input input-bordered w-full" placeholder="Dashboard name" aria-label="Dashboard name" />
    </SidebarDialog>

    <!-- Share, New and Duplicate for a shared dashboard -->
    <SidebarDialog v-if="showShareModal" :title="SHARE_LABELS[modalMode].title" :submit-text="SHARE_LABELS[modalMode].submitText" @submit="handleModalSubmit" @close="showShareModal = false">
      <label class="form-control">
        <span class="label label-text">Dashboard name</span>
        <input v-model="shareForm.name" type="text" required autofocus class="input input-bordered w-full" placeholder="My Dashboard" />
      </label>

      <div class="form-control mt-2">
        <span class="label label-text">Folder</span>
        <div class="flex gap-4 mb-2 text-sm">
          <label class="flex items-center gap-2 cursor-pointer">
            <input v-model="shareForm.mode" type="radio" class="radio radio-sm" value="existing" :disabled="knownFolders.length === 0" />
            Existing
          </label>
          <label class="flex items-center gap-2 cursor-pointer">
            <input v-model="shareForm.mode" type="radio" class="radio radio-sm" value="new" />
            New
          </label>
        </div>
        <select v-if="shareForm.mode === 'existing'" v-model="shareForm.folder" class="select select-bordered w-full" aria-label="Folder">
          <option value="">(Root)</option>
          <option v-for="folder in knownFolders" :key="folder" :value="folder">{{ folder }}</option>
        </select>
        <input v-else v-model="shareForm.folder" type="text" class="input input-bordered w-full" placeholder="e.g. ops.prod" aria-label="Folder" />
        <p class="text-xs text-base-content/60 mt-1">Use dots for subfolders (e.g. <code>ops.prod</code>)</p>
      </div>
    </SidebarDialog>

    <BaseDialog v-if="showImport" title="Import Dashboards" @close="showImport = false">
      <input type="file" accept=".json" autofocus class="file-input file-input-bordered w-full" aria-label="Dashboard file" @change="handleImportFile" />
      <p class="text-xs text-base-content/60 mt-1">Select a JSON file exported from NATS Dashboard</p>

      <div v-if="importResults" class="mt-4 p-3 rounded-lg bg-base-200 text-sm space-y-1" role="status">
        <div v-if="importResults.success > 0" class="text-success">
          ✓ Imported {{ importResults.success }} dashboard{{ importResults.success !== 1 ? 's' : '' }}
        </div>
        <div v-if="importResults.skipped > 0" class="text-warning">
          <TriangleAlert class="inline align-[-2px]" :size="14" aria-hidden="true" /> Skipped {{ importResults.skipped }} dashboard{{ importResults.skipped !== 1 ? 's' : '' }}
        </div>
        <div v-if="importResults.errors.length > 0" class="text-error">
          <div class="font-bold">Errors:</div>
          <div v-for="(error, i) in importResults.errors" :key="i" class="font-mono text-xs">{{ error }}</div>
        </div>
      </div>
    </BaseDialog>

    <!-- Confirm Delete Dialog -->
    <ConfirmDialog
      v-model="showConfirmDelete"
      :title="deleteConfirmTitle"
      :message="deleteConfirmMessage"
      details="This action cannot be undone."
      confirm-text="Delete"
      variant="danger"
      @confirm="handleDelete"
    />
  </div>
</template>

<script setup lang="ts">
import { Cloud, FileDown, FileUp, LayoutDashboard, Plug, RefreshCw, TriangleAlert } from '@lucide/vue'
import { ref, computed, watch, onMounted, inject } from 'vue'
import { useDashboardStore } from '@/stores/dashboard'
import { useNatsStore } from '@/stores/nats'
import DashboardListItem from './DashboardListItem.vue'
import DashboardTree from './DashboardTree.vue'
import SidebarDialog from './SidebarDialog.vue'
import BaseDialog from '@/components/ui/BaseDialog.vue'
import ConfirmDialog from '@/components/common/ConfirmDialog.vue'
import type { Dashboard } from '@/types/dashboard'

const emit = defineEmits(['close'])

const dashboardStore = useDashboardStore()
const natsStore = useNatsStore()

const activeTab = ref<'local' | 'shared'>('local')

// VisualizerView's confirm dialog.
const requestConfirm = inject<(title: string, message: string, onConfirm: () => void, confirmText?: string) => void>('requestConfirm')

/**
 * Run `action` (which opens another dashboard) unless the open shared one has
 * unsaved edits; then ask first. Only a shared dashboard can be dirty: a local
 * one saves every change as it is made.
 */
function unlessUnsaved(action: () => void) {
  if (!dashboardStore.isDirty || !requestConfirm) return action()
  const name = dashboardStore.activeDashboard?.name || 'this dashboard'
  requestConfirm(
    'Discard unsaved changes?',
    `"${name}" has changes that are not saved. Opening another dashboard discards them.`,
    action,
    'Discard',
  )
}

const nameDialog = ref<{ title: string; submitText: string; name: string; save: (name: string) => void } | null>(null)

const showShareModal = ref(false)
const SHARE_LABELS = {
  share: { title: 'Share to KV', submitText: 'Share' },
  create: { title: 'Create Shared Dashboard', submitText: 'Create' },
  duplicate: { title: 'Duplicate Shared Dashboard', submitText: 'Duplicate' },
}
const modalMode = ref<keyof typeof SHARE_LABELS>('share')
const shareForm = ref({
  id: '',
  name: '',
  folder: '',
  mode: 'existing' as 'existing' | 'new'
})

const showImport = ref(false)
const importResults = ref<{ success: number; skipped: number; errors: string[] } | null>(null)

const showConfirmDelete = ref(false)
const deleteId = ref<string | null>(null)
const deleteType = ref<'local' | 'remote'>('local')

const dashboards = computed(() => dashboardStore.localDashboards)
const remoteKeys = computed(() => dashboardStore.remoteKeys)
const knownFolders = computed(() => dashboardStore.knownFolders)

const activeDashboardId = computed(() => {
  if (activeTab.value === 'local' && dashboardStore.activeDashboard?.storage === 'local') {
    return dashboardStore.activeDashboardId
  }
  if (activeTab.value === 'shared' && dashboardStore.activeDashboard?.storage === 'kv') {
    return dashboardStore.activeDashboard.kvKey || null
  }
  return null
})

const remoteTree = computed(() => {
  const tree: any = {}
  for (const key of remoteKeys.value) {
    const parts = key.split('.')
    let current = tree
    for (let i = 0; i < parts.length; i++) {
      const part = parts[i]
      if (i === parts.length - 1) {
        current[part] = key
      } else {
        if (!current[part]) current[part] = {}
        current = current[part]
      }
    }
  }
  return tree
})

const storageInfo = computed(() => dashboardStore.getStorageSize())
const storageKB = computed(() => (storageInfo.value.sizeKB / 1024).toFixed(2))
const storagePercent = computed(() => Math.min(storageInfo.value.sizePercent, 100))
const storageClass = computed(() => {
  const percent = storagePercent.value
  if (percent >= 90) return 'storage-critical'
  if (percent >= 70) return 'storage-warning'
  return 'storage-ok'
})

const deleteConfirmTitle = computed(() => {
  return deleteType.value === 'local' ? 'Delete Local Dashboard?' : 'Delete Shared Dashboard?'
})

const deleteConfirmMessage = computed(() => {
  return `This will permanently delete the dashboard.`
})

function closeSidebar() {
  emit('close')
}

function selectDashboard(dashboard: Dashboard) {
  unlessUnsaved(() => {
    dashboardStore.setActiveDashboard(dashboard)
    emit('close')
  })
}

function selectRemoteDashboard(key: string) {
  unlessUnsaved(() => {
    dashboardStore.loadRemoteDashboard(key)
    emit('close')
  })
}

function createNewDashboard() {
  if (activeTab.value === 'local') {
    nameDialog.value = {
      title: 'New Dashboard', submitText: 'Create', name: 'New Dashboard',
      // Creating opens the new dashboard.
      save: name => unlessUnsaved(() => { dashboardStore.createDashboard(name) }),
    }
  } else {
    shareForm.value = {
      id: '',
      name: 'New Dashboard',
      folder: '',
      mode: knownFolders.value.length > 0 ? 'existing' : 'new'
    }
    modalMode.value = 'create'
    showShareModal.value = true
  }
}

function startRename(id: string) {
  const dashboard = dashboards.value.find(d => d.id === id)
  if (!dashboard) return
  nameDialog.value = {
    title: 'Rename Dashboard', submitText: 'Rename', name: dashboard.name,
    save: name => { dashboardStore.renameDashboard(id, name) },
  }
}

function startRemoteRename(key: string) {
  const active = dashboardStore.activeDashboard
  const current = active?.storage === 'kv' && active.kvKey === key
    ? active.name
    : dashboardStore.remoteNames[key] || key.split('.').pop() || key
  nameDialog.value = {
    title: 'Rename Dashboard', submitText: 'Rename', name: current,
    save: name => { dashboardStore.renameRemoteDashboard(key, name) },
  }
}

function startDuplicateLocal(id: string) {
  const dashboard = dashboards.value.find(d => d.id === id)
  if (!dashboard) return
  nameDialog.value = {
    title: 'Duplicate Dashboard', submitText: 'Duplicate', name: `${dashboard.name} (Copy)`,
    save: name => { dashboardStore.duplicateDashboard(id, name) },
  }
}

function submitName() {
  const dialog = nameDialog.value
  const name = dialog?.name.trim()
  if (!dialog || !name) return
  nameDialog.value = null
  dialog.save(name)
}

function exportDashboard(id: string) {
  const json = dashboardStore.exportDashboard(id)
  if (!json) return
  const dashboard = dashboards.value.find(d => d.id === id)
  if (!dashboard) return
  downloadJSON(json, `${dashboard.name}.json`)
}

function exportAllDashboards() {
  const json = dashboardStore.exportAllDashboards()
  const timestamp = new Date().toISOString().split('T')[0]
  downloadJSON(json, `nats-dashboards-${timestamp}.json`)
}

function downloadJSON(json: string, filename: string) {
  const blob = new Blob([json], { type: 'application/json' })
  const url = URL.createObjectURL(blob)
  const a = document.createElement('a')
  a.href = url
  a.download = filename
  a.click()
  URL.revokeObjectURL(url)
}

function openImport() {
  importResults.value = null // not the last import's
  showImport.value = true
}

async function handleImportFile(event: Event) {
  const target = event.target as HTMLInputElement
  const file = target.files?.[0]
  if (!file) return
  try {
    const text = await file.text()
    const results = dashboardStore.importDashboards(text, 'merge')
    importResults.value = results
    target.value = ''
  } catch (err) {
    console.error('[Sidebar] Import error:', err)
    importResults.value = { success: 0, skipped: 0, errors: ['Failed to read file'] }
  }
}

function confirmDelete(idOrKey: string, type: 'local' | 'remote') {
  deleteId.value = idOrKey
  deleteType.value = type
  showConfirmDelete.value = true
}

function handleDelete() {
  if (!deleteId.value) return
  if (deleteType.value === 'local') {
    dashboardStore.deleteDashboard(deleteId.value)
  } else {
    dashboardStore.deleteRemoteDashboard(deleteId.value)
  }
  deleteId.value = null
}

function handleShare(id: string) {
  const dashboard = dashboards.value.find(d => d.id === id)
  if (!dashboard) return
  shareForm.value = {
    id: id,
    name: dashboard.name,
    folder: '',
    mode: knownFolders.value.length > 0 ? 'existing' : 'new'
  }
  modalMode.value = 'share'
  showShareModal.value = true
}

function handleModalSubmit() {
  if (!shareForm.value.name.trim()) return
  const form = { ...shareForm.value, name: shareForm.value.name.trim(), folder: shareForm.value.folder.trim() }

  // Sharing and creating both open the result, so they go through the check.
  if (modalMode.value === 'share') {
    unlessUnsaved(() => { dashboardStore.uploadLocalToRemote(form.id, form.folder, form.name) })
  } else if (modalMode.value === 'create') {
    unlessUnsaved(() => { dashboardStore.createRemoteDashboard(form.name, form.folder) })
  } else if (modalMode.value === 'duplicate') {
    dashboardStore.duplicateRemoteDashboard(
      shareForm.value.id, // sourceKey
      shareForm.value.name.trim(),
      shareForm.value.folder.trim()
    )
  }
  
  showShareModal.value = false
  emit('close')
}

async function handleRemoteDuplicate(key: string) {
  const json = await dashboardStore.fetchRemoteDashboardJson(key)
  if (!json) return

  let currentName = 'Dashboard'
  try {
    const parsed = JSON.parse(json)
    currentName = parsed.name
  } catch {}

  const lastDot = key.lastIndexOf('.')
  let currentFolder = ''
  if (lastDot > -1) {
    currentFolder = key.substring(0, lastDot)
  }

  shareForm.value = {
    id: key,
    name: `${currentName} (Copy)`,
    folder: currentFolder,
    mode: knownFolders.value.length > 0 ? 'existing' : 'new'
  }
  
  modalMode.value = 'duplicate'
  showShareModal.value = true
}

async function handleRemoteExport(key: string) {
  const json = await dashboardStore.fetchRemoteDashboardJson(key)
  if (!json) return
  
  let filename = 'shared-dashboard.json'
  try {
    const parsed = JSON.parse(json)
    if (parsed.name) filename = `${parsed.name}.json`
  } catch {}
  
  const exportData = {
    version: '1.0',
    exportDate: Date.now(),
    appVersion: '0.1.0',
    dashboards: [JSON.parse(json)]
  }
  
  downloadJSON(JSON.stringify(exportData, null, 2), filename)
}

onMounted(() => {
  if (dashboardStore.activeDashboard?.storage === 'kv') {
    activeTab.value = 'shared'
  }
  if (!dashboardStore.enableSharedDashboards) {
    activeTab.value = 'local'
  }
})

watch(() => dashboardStore.enableSharedDashboards, (enabled) => {
  if (!enabled) activeTab.value = 'local'
})

watch(() => dashboardStore.activeDashboard?.storage, (storage) => {
  if (storage === 'kv' && dashboardStore.enableSharedDashboards) {
    activeTab.value = 'shared'
  } else if (storage === 'local') {
    activeTab.value = 'local'
  }
})
</script>

<style scoped>
/* The parent drawer wrapper sets width and position; this fills it. */
.sidebar-container {
  height: 100%;
  width: 100%;
  display: flex;
  flex-direction: column;
}

.sidebar {
  width: 100%;
  height: 100%;
  background: oklch(var(--b1));
  border-right: 1px solid oklch(var(--b3));
  display: flex;
  flex-direction: column;
  overflow: hidden;
}

.sidebar-header {
  padding: 20px;
  border-bottom: 1px solid oklch(var(--b3));
  display: flex;
  align-items: center;
  justify-content: space-between;
  flex-shrink: 0;
}

.sidebar-title {
  margin: 0;
  font-size: 16px;
  font-weight: 600;
  text-transform: uppercase;
  letter-spacing: 0.5px;
  color: oklch(var(--bc));
  white-space: nowrap;
}

.close-btn {
  background: none;
  border: none;
  color: oklch(var(--bc) / 0.5);
  font-size: 24px;
  cursor: pointer;
  padding: 4px;
  display: block; 
}

.storage-tabs {
  display: flex;
  padding: 12px;
  gap: 8px;
  border-bottom: 1px solid oklch(var(--b3));
}

.tab-btn {
  flex: 1;
  padding: 6px;
  background: transparent;
  border: 1px solid oklch(var(--b3));
  border-radius: 4px;
  color: oklch(var(--bc) / 0.5);
  cursor: pointer;
  font-size: 13px;
  font-weight: 500;
  transition: all 0.2s;
}

.tab-btn:hover {
  color: oklch(var(--bc));
  border-color: oklch(var(--a));
}

.tab-btn.active {
  background: oklch(var(--a));
  border-color: oklch(var(--a));
  color: white;
}

.sidebar-body {
  flex: 1;
  overflow-y: auto;
  padding: 12px;
}

.dashboard-tree-container {
  display: flex;
  flex-direction: column;
  gap: 4px;
}

.empty-state {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  padding: 40px 20px;
  color: oklch(var(--bc) / 0.5);
  text-align: center;
}

.empty-icon {
  font-size: 48px;
  margin-bottom: 12px;
  opacity: 0.5;
}

.empty-text {
  font-size: 14px;
  margin-bottom: 4px;
}

.empty-subtext {
  font-size: 11px;
  font-family: var(--mono);
  opacity: 0.7;
}

.dashboard-list {
  display: flex;
  flex-direction: column;
  gap: 4px;
}

.sidebar-footer {
  padding: 16px;
  border-top: 1px solid oklch(var(--b3));
  flex-shrink: 0;
}

.storage-indicator {
  margin-bottom: 12px;
}

.storage-bar-bg {
  height: 4px;
  background: rgba(255, 255, 255, 0.1);
  border-radius: 2px;
  overflow: hidden;
  margin-bottom: 6px;
}

.storage-bar-fill {
  height: 100%;
  background: oklch(var(--su));
  transition: all 0.3s;
}

.storage-indicator.storage-warning .storage-bar-fill {
  background: oklch(var(--wa));
}

.storage-indicator.storage-critical .storage-bar-fill {
  background: oklch(var(--er));
}

.storage-text {
  font-size: 11px;
  color: oklch(var(--bc) / 0.5);
  text-align: center;
}

.action-buttons {
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.btn-action {
  width: 100%;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 8px;
  padding: 10px 12px;
  background: rgba(255, 255, 255, 0.1);
  border: 1px solid oklch(var(--b3));
  border-radius: 6px;
  color: oklch(var(--bc));
  font-size: 13px;
  font-weight: 500;
  cursor: pointer;
  transition: all 0.2s;
  white-space: nowrap;
}

.btn-action:hover:not(:disabled) {
  background: rgba(255, 255, 255, 0.15);
  border-color: oklch(var(--a));
}

.btn-action:disabled {
  opacity: 0.5;
  cursor: not-allowed;
}

.btn-action.btn-new {
  background: oklch(var(--p));
  border-color: oklch(var(--p));
  color: white;
}

.btn-action.btn-new:hover:not(:disabled) {
  background: var(--color-primary-hover);
}

.btn-icon {
  font-size: 16px;
  line-height: 1;
}

.btn-text {
  flex: 1;
}
</style>
