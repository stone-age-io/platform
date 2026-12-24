<template>
  <!-- Not a form: many buttons in the panels have no type, and would submit it. -->
  <BaseDialog v-if="modelValue && widgetId" title="Configure Widget" :width="widgetType === 'map' ? 'max-w-3xl' : 'max-w-2xl'" @close="close">
    <ConfigCommon :form="form" :errors="errors" />

    <!-- Data Source (Shared by visualization widgets) -->
    <ConfigDataSource
      v-if="showDataSourceConfig"
      :form="form"
      :errors="errors"
      :allow-multiple="isMultiSubject"
      :hide-time-window="widgetType === 'chart'"
      :hide-json-path="widgetType === 'chart' || widgetType === 'image'"
      :hide-buffer-size="widgetType === 'image'"
      :show-timestamp-path="widgetType !== 'image'"
      show-system-filter
    />

    <component 
      v-if="activeConfigComponent"
      :is="activeConfigComponent"
      :form="form"
      :errors="errors"
    />

    <template #actions>
      <button type="button" class="btn btn-ghost" @click="close">Cancel</button>
      <button type="button" class="btn btn-primary" @click="save">Save Changes</button>
    </template>
  </BaseDialog>
</template>

<script setup lang="ts">
import { toRef } from 'vue'
import { useWidgetForm } from '@/composables/useWidgetForm'
import BaseDialog from '@/components/ui/BaseDialog.vue'
import ConfigCommon from './config/ConfigCommon.vue'
import ConfigDataSource from './config/ConfigDataSource.vue'

const props = defineProps<{
  modelValue: boolean
  widgetId: string | null
}>()

const emit = defineEmits<{
  'update:modelValue': [value: boolean]
  saved: []
}>()

const { form, errors, widgetType, activeConfigComponent, showDataSourceConfig, isMultiSubject, save, close } =
  useWidgetForm({
    widgetId: toRef(props, 'widgetId'),
    onSaved: () => emit('saved'),
    onClose: () => emit('update:modelValue', false),
  })
</script>
