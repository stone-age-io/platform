<!-- The ⋮ menu on a dashboard in the sidebar, for the local list and the shared tree. -->
<template>
  <div ref="root" class="dashboard-menu" @click.stop>
    <button
      class="menu-toggle touch-target"
      :class="{ 'is-open': open }"
      title="Dashboard actions"
      aria-label="Dashboard actions"
      :aria-expanded="open"
      @click="open = !open"
    >
      ⋮
    </button>

    <!-- Every item closes the menu; the click bubbles here after its own handler. -->
    <div v-if="open" class="menu-panel" @click="open = false">
      <button class="menu-item" @click="$emit('startup')"><House :size="16" aria-hidden="true" />Set as Startup</button>
      <button v-if="canShare" class="menu-item" @click="$emit('share')"><CloudUpload :size="16" aria-hidden="true" />Share to KV</button>
      <div class="menu-divider"></div>
      <button class="menu-item" @click="$emit('rename')"><Pencil :size="16" aria-hidden="true" />Rename</button>
      <button class="menu-item" @click="$emit('duplicate')"><Copy :size="16" aria-hidden="true" />Duplicate</button>
      <button class="menu-item" @click="$emit('export')"><FileDown :size="16" aria-hidden="true" />Export</button>
      <div class="menu-divider"></div>
      <button class="menu-item danger" @click="$emit('delete')"><Trash2 :size="16" aria-hidden="true" />Delete</button>
    </div>
  </div>
</template>

<script setup lang="ts">
import { CloudUpload, Copy, FileDown, House, Pencil, Trash2 } from '@lucide/vue'
import { ref } from 'vue'
import { onClickOutside } from '@vueuse/core'

defineProps<{
  /** Offer "Share to KV": a local dashboard only. */
  canShare?: boolean
}>()

defineEmits<{
  startup: []
  share: []
  rename: []
  duplicate: []
  export: []
  delete: []
}>()

const open = ref(false)
const root = ref<HTMLElement | null>(null)
onClickOutside(root, () => { open.value = false })
</script>

<style scoped>
.dashboard-menu {
  position: relative;
  flex-shrink: 0;
}

.menu-toggle {
  width: 32px;
  height: 32px;
  display: flex;
  align-items: center;
  justify-content: center;
  background: transparent;
  border: none;
  border-radius: 4px;
  color: var(--muted);
  cursor: pointer;
  font-size: 18px;
  transition: all 0.2s;
}

.menu-toggle:hover,
.menu-toggle.is-open {
  background: oklch(var(--bc) / 0.1);
  color: var(--text);
}

.menu-panel {
  position: absolute;
  top: 100%;
  right: 0;
  margin-top: 4px;
  background: var(--panel);
  border: 1px solid var(--border);
  border-radius: 6px;
  box-shadow: 0 4px 12px rgba(0, 0, 0, 0.5);
  min-width: 180px;
  overflow: hidden;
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
  padding: 12px 14px; /* 44px tall: a touch target */
  background: transparent;
  border: none;
  cursor: pointer;
  color: var(--text);
  font-size: 13px;
  font-weight: 400;
  text-align: left;
}

.menu-item:hover {
  background: oklch(var(--bc) / 0.1);
}

.menu-item.danger {
  color: var(--color-error);
}

.menu-item.danger:hover {
  background: var(--color-error-bg);
}

.menu-divider {
  height: 1px;
  background: var(--border);
  margin: 4px 0;
}
</style>
