<!-- The shell for the dashboard sidebar's dialogs. Mount it with v-if. The body is
     a form, so Enter submits. -->
<template>
  <Teleport to="body">
    <!-- Keys stop here. Past it, Esc would also close the sidebar and a letter
         on a focused button would fire a dashboard shortcut. -->
    <dialog class="modal modal-open" :aria-labelledby="titleId" @keydown.esc="$emit('close')" @keydown.stop>
      <form ref="form" class="modal-box max-w-sm outline-none" tabindex="-1" @submit.prevent="$emit('submit')">
        <h3 :id="titleId" class="font-bold text-lg mb-4">{{ title }}</h3>
        <slot />
        <div class="modal-action">
          <button type="button" class="btn btn-ghost" @click="$emit('close')">{{ submitText ? 'Cancel' : 'Close' }}</button>
          <button v-if="submitText" type="submit" class="btn btn-primary">{{ submitText }}</button>
        </div>
      </form>
      <div class="modal-backdrop" @click="$emit('close')"></div>
    </dialog>
  </Teleport>
</template>

<script setup lang="ts">
import { onMounted, ref, useId } from 'vue'

defineProps<{
  title: string
  /** The submit button. Without it the dialog has only Close. */
  submitText?: string
}>()

defineEmits<{
  submit: []
  close: []
}>()

const titleId = useId()
const form = ref<HTMLFormElement | null>(null)

onMounted(() => {
  const input = form.value?.querySelector('input')
  input?.focus()
  input?.select()
})
</script>
