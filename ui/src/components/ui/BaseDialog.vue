<!-- The shell for the Visualizer's dialogs: title, scrolling body, buttons.
     Mount it with v-if. Focus goes to the first `autofocus` element inside. -->
<template>
  <Teleport to="body">
    <!-- Keys stop here. Past it, Esc would also close the sidebar and a letter
         on a focused button would fire a dashboard shortcut. -->
    <dialog class="modal modal-open" :aria-labelledby="titleId" @keydown.esc="$emit('close')" @keydown.stop>
      <div ref="box" class="modal-box flex flex-col outline-none" :class="width" tabindex="-1">
        <h3 :id="titleId" class="font-bold text-lg mb-4 break-words">{{ title }}</h3>
        <!-- The negative margin leaves room for focus rings, which overflow clips. -->
        <div class="min-h-0 overflow-y-auto -mx-6 px-6 py-1">
          <slot />
        </div>
        <div class="modal-action">
          <slot name="actions">
            <button type="button" class="btn" autofocus @click="$emit('close')">Close</button>
          </slot>
        </div>
      </div>
      <!-- Beside the box, not around it: a text selection dragged out of the box
           must not count as a click on the backdrop. -->
      <div class="modal-backdrop" @click="$emit('close')"></div>
    </dialog>
  </Teleport>
</template>

<script setup lang="ts">
import { onMounted, ref, useId } from 'vue'

withDefaults(defineProps<{
  title: string
  /** A Tailwind max-width class. */
  width?: string
}>(), { width: 'max-w-sm' })

defineEmits<{ close: [] }>()

const titleId = useId()
const box = ref<HTMLElement | null>(null)

onMounted(() => {
  const target = box.value?.querySelector<HTMLElement>('[autofocus]') ?? box.value
  target?.focus()
  if (target instanceof HTMLInputElement) target.select()
})
</script>
