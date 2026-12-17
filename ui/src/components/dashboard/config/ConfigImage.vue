<template>
  <div class="config-image">
    <div class="form-group">
      <label>Mark stale after (ms)</label>
      <input
        v-model.number="form.imageStalenessThreshold"
        type="number"
        class="form-input"
        :class="{ 'has-error': errors.imageStalenessThreshold }"
        min="0"
        step="1000"
      />
      <div v-if="errors.imageStalenessThreshold" class="error-text">
        {{ errors.imageStalenessThreshold }}
      </div>
      <div v-else class="help-text">
        An old picture looks the same as a live one. Set this to a few times the
        camera's interval. 0 = never.
      </div>
    </div>
    <div class="help-text">
      Each message must be the picture itself (JPEG, PNG or WebP), not JSON.
      A NATS message is 1 MB at most by default.
    </div>
  </div>
</template>

<script setup lang="ts">
import type { WidgetFormState } from '@/types/config'

defineProps<{
  form: WidgetFormState
  errors: Record<string, string>
}>()
</script>
