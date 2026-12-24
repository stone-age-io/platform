<!-- A BaseDialog around a short form, so Enter submits. -->
<template>
  <BaseDialog :title="title" @close="$emit('close')">
    <form :id="formId" @submit.prevent="$emit('submit')">
      <slot />
    </form>
    <template #actions>
      <button type="button" class="btn btn-ghost" @click="$emit('close')">Cancel</button>
      <button type="submit" class="btn btn-primary" :form="formId">{{ submitText }}</button>
    </template>
  </BaseDialog>
</template>

<script setup lang="ts">
import { useId } from 'vue'
import BaseDialog from '@/components/ui/BaseDialog.vue'

defineProps<{
  title: string
  submitText: string
}>()

defineEmits<{
  submit: []
  close: []
}>()

const formId = useId()
</script>
