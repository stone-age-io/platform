<template>
  <BaseDialog v-if="modelValue" title="Keyboard Shortcuts" @close="close">
    <div class="shortcuts-list">
      <div v-for="(s, i) in shortcuts" :key="i" class="shortcut-row">
        <div class="keys">
          <kbd>{{ formatKey(s.key) }}</kbd>
        </div>
        <div class="desc">{{ s.description }}</div>
      </div>

      <div class="shortcut-row">
        <div class="keys"><kbd>?</kbd></div>
        <div class="desc">Show this help menu</div>
      </div>
    </div>
    <p class="mt-4 text-xs text-base-content/60">Shortcuts are disabled while typing in text fields.</p>
  </BaseDialog>
</template>

<script setup lang="ts">
import BaseDialog from '@/components/ui/BaseDialog.vue'
import type { ShortcutDefinition } from '@/composables/useKeyboardShortcuts'

defineProps<{
  modelValue: boolean
  shortcuts: ShortcutDefinition[]
}>()

const emit = defineEmits<{
  'update:modelValue': [value: boolean]
}>()

function close() {
  emit('update:modelValue', false)
}

function formatKey(key: string): string {
  if (key.toLowerCase() === 'escape') return 'Esc'
  return key.toUpperCase()
}
</script>

<style scoped>
.shortcut-row {
  display: flex;
  align-items: center;
  margin-bottom: 12px;
  padding-bottom: 12px;
  border-bottom: 1px solid rgba(255,255,255,0.05);
}

.shortcut-row:last-child {
  border-bottom: none;
  margin-bottom: 0;
  padding-bottom: 0;
}

.keys {
  width: 60px;
  display: flex;
  align-items: center;
  flex-shrink: 0;
}

kbd {
  background: rgba(255,255,255,0.1);
  border: 1px solid oklch(var(--b3));
  border-radius: 4px;
  padding: 4px 8px;
  font-family: var(--mono);
  font-size: 14px;
  font-weight: 600;
  min-width: 32px;
  text-align: center;
  box-shadow: 0 2px 0 rgba(0,0,0,0.2);
  color: oklch(var(--bc));
}

.desc {
  font-size: 14px;
  color: oklch(var(--bc));
}
</style>
