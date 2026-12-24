<template>
  <BaseDialog v-if="modelValue" title="Dashboard Variables" width="max-w-lg" @close="close">
    <div v-if="variables.length === 0" class="empty-state">
      No variables defined. Add one to create dynamic dashboards.
    </div>

    <div class="variables-list">
      <div v-for="(v, index) in variables" :key="v.id" class="variable-row">
        <div class="variable-summary" @click="toggleEdit(index)">
          <span class="var-name">{{ v.name }}</span>
          <span class="var-type">{{ v.type }}</span>
          <span class="var-default">{{ v.defaultValue }}</span>
          <button class="btn-icon danger touch-target" aria-label="Delete variable" @click.stop="removeVariable(index)">✕</button>
        </div>

        <div v-if="editingIndex === index" class="variable-form">
          <div class="form-group">
            <label>Name (used in templates as <code>{{ formatUsage(v.name) }}</code>)</label>
            <input v-model="v.name" type="text" class="form-input" placeholder="device_id" />
          </div>

          <div class="form-group">
            <label>Label</label>
            <input v-model="v.label" type="text" class="form-input" placeholder="Device" />
          </div>

          <div class="form-group">
            <label>Type</label>
            <select v-model="v.type" class="form-input">
              <option value="text">Text Input</option>
              <option value="select">Dropdown</option>
            </select>
          </div>

          <div v-if="v.type === 'select'" class="form-group">
            <label>Options (comma separated)</label>
            <input 
              :value="v.options?.join(', ')" 
              @change="updateOptions(index, ($event.target as HTMLInputElement).value)"
              @keyup.enter="($event.target as HTMLInputElement).blur()"
              type="text" 
              class="form-input" 
              placeholder="prod, dev, stage" 
            />
            <div class="help-text">Type options separated by commas. Press Enter or click away to save.</div>
          </div>

          <div class="form-group">
            <label>Default Value</label>
            <input v-model="v.defaultValue" type="text" class="form-input" />
          </div>

          <button class="btn btn-sm" @click="saveVariable(index, v)">Done</button>
        </div>
      </div>
    </div>

    <button class="btn-add" @click="addVariable">
      + Add Variable
    </button>
  </BaseDialog>
</template>

<script setup lang="ts">
import { ref, computed } from 'vue'
import { useDashboardStore } from '@/stores/dashboard'
import BaseDialog from '@/components/ui/BaseDialog.vue'
import { useConfirm } from '@/composables/useConfirm'
import type { DashboardVariable } from '@/types/dashboard'

defineProps<{
  modelValue: boolean
}>()

const emit = defineEmits<{
  'update:modelValue': [value: boolean]
}>()

const dashboardStore = useDashboardStore()
const { confirm } = useConfirm()
const editingIndex = ref<number | null>(null)

const variables = computed(() => dashboardStore.activeDashboard?.variables || [])

function addVariable() {
  const newVar: DashboardVariable = {
    id: Date.now().toString(),
    name: 'new_var',
    label: 'New Variable',
    type: 'text',
    defaultValue: '',
    options: []
  }
  dashboardStore.addVariable(newVar)
  editingIndex.value = variables.value.length - 1
}

async function removeVariable(index: number) {
  const confirmed = await confirm({
    title: 'Delete Variable',
    message: 'Are you sure you want to delete this variable?',
    details: 'Widgets using this variable will show the raw template syntax.',
    confirmText: 'Delete',
    variant: 'danger'
  })
  if (!confirmed) return

  dashboardStore.removeVariable(index)
  if (editingIndex.value === index) editingIndex.value = null
}

function toggleEdit(index: number) {
  if (editingIndex.value === index) editingIndex.value = null
  else editingIndex.value = index
}

function updateOptions(index: number, value: string) {
  const opts = value.split(',').map(s => s.trim()).filter(s => s)
  const v = { ...variables.value[index], options: opts }
  dashboardStore.updateVariable(index, v)
}

function saveVariable(index: number, v: DashboardVariable) {
  dashboardStore.updateVariable(index, v)
  editingIndex.value = null
}

function close() {
  emit('update:modelValue', false)
  editingIndex.value = null
}

function formatUsage(name: string) {
  return `{${name}}`
}
</script>

<style scoped>
.empty-state {
  text-align: center;
  color: oklch(var(--bc) / 0.5);
  padding: 20px;
  font-style: italic;
}

.variables-list {
  display: flex;
  flex-direction: column;
  gap: 8px;
  margin-bottom: 16px;
}

.variable-row {
  border: 1px solid oklch(var(--b3));
  border-radius: 6px;
  overflow: hidden;
}

.variable-summary {
  display: flex;
  align-items: center;
  gap: 12px;
  padding: 10px;
  background: rgba(0, 0, 0, 0.1);
  cursor: pointer;
}

.variable-summary:hover {
  background: rgba(0, 0, 0, 0.2);
}

.var-name { font-weight: 600; color: oklch(var(--a)); flex: 1; }
.var-type { font-size: 11px; color: oklch(var(--bc) / 0.5); text-transform: uppercase; }
.var-default { font-size: 12px; color: oklch(var(--bc)); font-family: var(--mono); }

.variable-form {
  padding: 12px;
  background: oklch(var(--b2));
  border-top: 1px solid oklch(var(--b3));
}

.btn-icon {
  background: transparent;
  border: none;
  color: oklch(var(--bc) / 0.5);
  cursor: pointer;
  padding: 4px;
}

.btn-icon.danger:hover { color: oklch(var(--er)); }

.btn-add {
  width: 100%;
  padding: 8px;
  background: transparent;
  border: 1px dashed oklch(var(--b3));
  color: oklch(var(--p));
  border-radius: 6px;
  cursor: pointer;
}

.btn-add:hover {
  background: var(--color-primary-hover);
  color: white;
  border-style: solid;
}
</style>
