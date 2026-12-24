<template>
  <BaseDialog v-if="modelValue" :title="title" width="max-w-2xl" @close="close">
    <div class="meta-row">
      <span class="meta-tag" :class="status">
        <component :is="statusIcon" :size="14" aria-hidden="true" /> {{ status.toUpperCase() }}
      </span>
      <span v-if="count !== undefined" class="meta-latency">
        {{ count }} {{ count === 1 ? 'reply' : 'replies' }}
      </span>
      <span v-if="latency !== undefined" class="meta-latency">
        <Timer :size="12" /> {{ latency }}ms
      </span>
    </div>

    <div class="response-content">
      <JsonViewer :data="formattedData" />
    </div>
    <template #actions>
      <button type="button" class="btn btn-ghost" @click="copyResponse">Copy</button>
      <button type="button" class="btn btn-primary" autofocus @click="close">Close</button>
    </template>
  </BaseDialog>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { Check, Timer, TriangleAlert } from '@lucide/vue'
import BaseDialog from '@/components/ui/BaseDialog.vue'
import JsonViewer from './JsonViewer.vue'
import { copyToClipboard } from '@/utils/clipboard'

const props = defineProps<{
  modelValue: boolean
  title: string
  status: 'success' | 'error'
  data: string
  latency?: number
  /** Set for a request that collects every reply: how many came back. */
  count?: number
}>()

const emit = defineEmits<{
  'update:modelValue': [value: boolean]
}>()

const statusIcon = computed(() => props.status === 'success' ? Check : TriangleAlert)

const formattedData = computed(() => {
  try {
    return JSON.parse(props.data)
  } catch {
    return props.data
  }
})

function close() {
  emit('update:modelValue', false)
}

function copyResponse() {
  const data = formattedData.value
  copyToClipboard(typeof data === 'object' ? JSON.stringify(data, null, 2) : String(data), 'Response')
}
</script>

<style scoped>
.meta-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-bottom: 16px;
}

.meta-tag {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  font-size: 11px;
  font-weight: 700;
  padding: 4px 8px;
  border-radius: 4px;
  text-transform: uppercase;
  letter-spacing: 0.5px;
}

.meta-tag.success { background: var(--color-success-bg); color: var(--color-success); }
.meta-tag.error { background: var(--color-error-bg); color: var(--color-error); }

.meta-latency {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  font-size: 12px;
  color: var(--muted);
  font-family: var(--mono);
}

.response-content {
  background: var(--input-bg);
  border: 1px solid var(--border);
  border-radius: 6px;
  padding: 16px;
  overflow-x: auto;
}
</style>
