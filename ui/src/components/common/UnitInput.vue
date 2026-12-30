<script setup lang="ts">
import { ref, shallowRef, watch } from 'vue'
import { bestUnit, type Unit } from '@/utils/units'

/**
 * An amount and a unit, for a value stored in base units (bytes, nanoseconds).
 * Empty and 0 both mean no limit, which the API spells as `none`: -1 for a
 * size, 0 for a duration.
 */
const props = defineProps<{
  modelValue: number
  units: Unit[]
  none: number
  /** The unit offered while there is no value. */
  defaultUnit: string
  label: string
  placeholder?: string
}>()

const emit = defineEmits<{ 'update:modelValue': [value: number] }>()

const amount = ref<number | ''>('')
const unit = shallowRef(props.units.find(u => u.label === props.defaultUnit) ?? props.units[0])

function toValue(): number {
  return amount.value ? Math.round(amount.value * unit.value.size) : props.none
}

// Skips our own emits, or typing "60" minutes would jump to "1" hour.
watch(() => props.modelValue, (value) => {
  if (value === toValue()) return
  if (value > 0) {
    unit.value = bestUnit(value, props.units)
    amount.value = value / unit.value.size
  } else {
    amount.value = ''
  }
}, { immediate: true })
</script>

<template>
  <div class="join w-full">
    <input
      v-model.number="amount"
      type="number"
      min="0"
      step="any"
      class="input input-bordered join-item font-mono flex-1 min-w-0"
      :aria-label="label"
      :placeholder="placeholder ?? 'Unlimited'"
      @input="emit('update:modelValue', toValue())"
    />
    <select
      v-model="unit"
      class="select select-bordered join-item"
      :aria-label="`${label} unit`"
      @change="emit('update:modelValue', toValue())"
    >
      <option v-for="u in units" :key="u.label" :value="u">{{ u.label }}</option>
    </select>
  </div>
</template>
