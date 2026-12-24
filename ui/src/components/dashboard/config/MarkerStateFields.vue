<template>
  <div class="marker-state-fields">
    <div class="form-row">
      <div class="input-group">
        <label>Default colour</label>
        <select
          v-model="defaultColor"
          class="form-input"
          :style="{ color: defaultColor }"
        >
          <option value="var(--color-info)" style="color: var(--color-info)">Info</option>
          <option value="var(--muted)" style="color: var(--muted)">Muted</option>
          <option value="var(--color-success)" style="color: var(--color-success)">Success</option>
          <option value="var(--color-warning)" style="color: var(--color-warning)">Warning</option>
          <option value="var(--color-error)" style="color: var(--color-error)">Error</option>
        </select>
      </div>
      <div class="input-group">
        <label>Default label</label>
        <input v-model="defaultLabel" type="text" class="form-input" placeholder="Unknown" />
      </div>
    </div>

    <div class="form-group">
      <label class="checkbox-label">
        <input type="checkbox" v-model="showStale" />
        <span>Grey out when nothing has arrived recently</span>
      </label>
      <div class="help-text">
        A device that stops publishing produces no message, so without this a
        marker keeps its last colour indefinitely.
        <slot name="stale-help" />
      </div>
    </div>

    <div v-if="showStale" class="form-row">
      <div class="input-group">
        <label>After (ms)</label>
        <input
          v-model.number="stalenessThreshold"
          type="number"
          class="form-input"
          min="1000"
          step="1000"
        />
      </div>
      <div class="input-group">
        <label>Stale label</label>
        <input v-model="staleLabel" type="text" class="form-input" placeholder="Stale" />
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import type { MarkerStateStyle } from '@/types/dashboard'

/**
 * The default and stale halves of a marker's state, shared by the floor plan
 * bindings and the map's dynamic markers. Mutated in place, like
 * StatusMappingEditor: both callers hold the object by reference.
 */
const props = defineProps<{ state: MarkerStateStyle }>()

function field<K extends 'defaultColor' | 'defaultLabel' | 'staleLabel'>(key: K, fallback: string) {
  return computed<string>({
    get: () => props.state[key] ?? fallback,
    set: (v) => { props.state[key] = v },
  })
}

const defaultColor = field('defaultColor', 'var(--color-info)')
const defaultLabel = field('defaultLabel', '')
const staleLabel = field('staleLabel', '')

const showStale = computed<boolean>({
  get: () => props.state.showStale ?? true,
  set: (v) => { props.state.showStale = v },
})

const stalenessThreshold = computed<number>({
  get: () => props.state.stalenessThreshold ?? 60000,
  set: (v) => { props.state.stalenessThreshold = v },
})
</script>

<style scoped>
.form-group {
  display: flex;
  flex-direction: column;
  gap: 4px;
  margin-bottom: 12px;
}

.form-row {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 12px;
  margin-bottom: 12px;
}

.input-group {
  display: flex;
  flex-direction: column;
  gap: 4px;
}

.form-group > label,
.input-group label {
  font-size: 11px;
  font-weight: 500;
  color: var(--muted);
}

/* `.form-group label` outranks `.checkbox-label`, so restate the row here. */
.form-group > label.checkbox-label {
  display: flex;
  align-items: center;
  gap: 8px;
  margin-bottom: 0;
  font-size: 13px;
  color: var(--text);
}
</style>
