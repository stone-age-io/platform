<script setup lang="ts">
import { RadioTower } from '@lucide/vue'
import { ref, computed, watch } from 'vue'
import { useRouter, useRoute } from 'vue-router'
import { useNatsStore } from '@/stores/nats'
import { useJetStreamManager } from '@/composables/useJetStreamManager'
import { useToast } from '@/composables/useToast'
import type { StreamFormData } from '@/types/jetstream'
import BaseCard from '@/components/ui/BaseCard.vue'
import UnitInput from '@/components/common/UnitInput.vue'
import { NANOS_PER_MIN } from '@/utils/duration'
import { BYTE_UNITS, DURATION_UNITS } from '@/utils/units'

const router = useRouter()
const route = useRoute()
const natsStore = useNatsStore()
const toast = useToast()
const { createStream, updateStream, getStreamInfo } = useJetStreamManager()

const streamName = route.params.name as string | undefined
const isEdit = computed(() => !!streamName)
const loading = ref(false)

const formData = ref<StreamFormData>({
  name: '',
  description: '',
  subjects: '',
  retention: 'limits',
  storage: 'file',
  maxMsgs: '-1',
  maxBytes: -1,
  maxMsgSize: -1,
  maxAge: 0,
  maxConsumers: '-1',
  maxMsgsPerSubject: '-1',
  numReplicas: '1',
  discard: 'old',
  duplicateWindow: 2 * NANOS_PER_MIN,
  allowDirect: true,
  compress: true,
})

let loaded = false

async function loadStream() {
  if (!streamName) return
  loading.value = true
  try {
    const info = await getStreamInfo(streamName)
    const c = info.config
    formData.value = {
      name: c.name,
      description: c.description || '',
      subjects: (c.subjects || []).join(', '),
      retention: c.retention as any,
      storage: c.storage as any,
      maxMsgs: String(c.max_msgs),
      maxBytes: c.max_bytes,
      maxMsgSize: c.max_msg_size,
      maxAge: c.max_age,
      maxConsumers: String(c.max_consumers),
      maxMsgsPerSubject: String(c.max_msgs_per_subject),
      numReplicas: String(c.num_replicas),
      discard: c.discard as any,
      duplicateWindow: c.duplicate_window,
      allowDirect: c.allow_direct,
      compress: c.compression === 's2',
    }
    loaded = true
  } catch {
    router.push('/nats/streams')
  } finally {
    loading.value = false
  }
}

async function handleSubmit() {
  if (!formData.value.name.trim()) {
    toast.error('Stream name is required')
    return
  }
  if (!formData.value.subjects.trim()) {
    toast.error('At least one subject is required')
    return
  }

  loading.value = true
  try {
    if (isEdit.value) {
      await updateStream(streamName!, formData.value)
    } else {
      await createStream(formData.value)
    }
    router.push('/nats/streams')
  } catch {
    // Error already toasted by composable
  } finally {
    loading.value = false
  }
}

// A refresh or a deep link opens this before the connection is up. Load once
// only: a reconnect must not overwrite what the user has typed.
watch(() => natsStore.isConnected, (connected) => {
  if (connected && isEdit.value && !loaded) loadStream()
}, { immediate: true })
</script>

<template>
  <div class="space-y-6">
    <div>
      <div class="breadcrumbs text-sm">
        <ul>
          <li><router-link to="/nats/streams">Streams</router-link></li>
          <li>{{ isEdit ? streamName : 'New' }}</li>
        </ul>
      </div>
      <h1 class="text-3xl font-bold">{{ isEdit ? 'Edit Stream' : 'Create Stream' }}</h1>
    </div>

    <!-- Not Connected -->
    <BaseCard v-if="!natsStore.isConnected">
      <div class="text-center py-12">
        <RadioTower :size="48" :stroke-width="1.5" class="mx-auto text-base-content/30" />
        <h3 class="text-xl font-bold mt-4">Not connected to NATS</h3>
      </div>
    </BaseCard>

    <form v-else @submit.prevent="handleSubmit" class="space-y-6">
      <div class="grid grid-cols-1 lg:grid-cols-2 gap-6 items-start">
        <!-- Left Column -->
        <div class="space-y-6">
          <BaseCard title="Basic Information">
            <div class="space-y-4">
              <div class="form-control">
                <label class="label"><span class="label-text font-bold">Name *</span></label>
                <input
                  v-model="formData.name"
                  type="text"
                  class="input input-bordered font-mono"
                  :disabled="isEdit"
                  required
                  placeholder="my-stream"
                />
              </div>
              <div class="form-control">
                <label class="label"><span class="label-text">Description</span></label>
                <textarea v-model="formData.description" class="textarea textarea-bordered" rows="2"></textarea>
              </div>
              <div class="form-control">
                <label class="label">
                  <span class="label-text font-bold">Subjects *</span>
                </label>
                <textarea
                  v-model="formData.subjects"
                  class="textarea textarea-bordered font-mono text-xs"
                  rows="3"
                  placeholder="sensors.>, logs.*, events.created"
                ></textarea>
                <label class="label"><span class="label-text-alt">Comma or newline separated. Supports wildcards: *, ></span></label>
              </div>
            </div>
          </BaseCard>

          <BaseCard title="Storage">
            <div class="space-y-4">
              <div class="form-control">
                <label class="label"><span class="label-text">Retention Policy</span></label>
                <select v-model="formData.retention" class="select select-bordered">
                  <option value="limits">Limits (default)</option>
                  <option value="interest">Interest</option>
                  <option value="workqueue">Work Queue</option>
                </select>
              </div>
              <div class="form-control">
                <label class="label"><span class="label-text">Storage Type</span></label>
                <select v-model="formData.storage" class="select select-bordered">
                  <option value="file">File (persistent)</option>
                  <option value="memory">Memory (fast, not persistent)</option>
                </select>
              </div>
              <div class="form-control">
                <label class="label"><span class="label-text">Discard Policy</span></label>
                <select v-model="formData.discard" class="select select-bordered">
                  <option value="old">Old (drop oldest)</option>
                  <option value="new">New (reject new)</option>
                </select>
              </div>
              <div class="form-control">
                <label class="label"><span class="label-text">Replicas</span></label>
                <input v-model="formData.numReplicas" type="number" min="1" max="5" class="input input-bordered font-mono" />
              </div>
              <div v-if="formData.storage === 'file'" class="form-control">
                <label class="label cursor-pointer justify-start gap-4">
                  <input v-model="formData.compress" type="checkbox" class="checkbox checkbox-primary" />
                  <span class="label-text">
                    <span class="font-medium">Compress</span>
                    <span class="block text-xs text-base-content/60 mt-1">Uses less disk on the server. Limits still count the uncompressed size.</span>
                  </span>
                </label>
              </div>
              <div class="form-control">
                <label class="label cursor-pointer justify-start gap-4">
                  <input v-model="formData.allowDirect" type="checkbox" class="checkbox checkbox-primary" />
                  <span class="label-text">
                    <span class="font-medium">Allow Direct Get</span>
                    <span class="block text-xs text-base-content/60 mt-1">Enable direct message access for faster reads</span>
                  </span>
                </label>
              </div>
            </div>
          </BaseCard>
        </div>

        <!-- Right Column -->
        <div class="space-y-6">
          <BaseCard title="Limits">
            <div class="grid grid-cols-1 gap-4">
              <div class="form-control">
                <label class="label"><span class="label-text">Max Messages</span></label>
                <input v-model="formData.maxMsgs" type="number" class="input input-bordered font-mono" />
              </div>
              <div class="form-control">
                <label class="label"><span class="label-text">Max Bytes</span></label>
                <UnitInput v-model="formData.maxBytes" label="Max bytes" :units="BYTE_UNITS" :none="-1" default-unit="MB" />
                <label v-if="natsStore.hosted" class="label"><span class="label-text-alt">Required with Synadia Cloud. It counts against your plan even while empty.</span></label>
              </div>
              <div class="form-control">
                <label class="label"><span class="label-text">Max Message Size</span></label>
                <UnitInput v-model="formData.maxMsgSize" label="Max message size" :units="BYTE_UNITS" :none="-1" default-unit="KB" />
              </div>
              <div class="form-control">
                <label class="label"><span class="label-text">Max Messages Per Subject</span></label>
                <input v-model="formData.maxMsgsPerSubject" type="number" class="input input-bordered font-mono" />
              </div>
              <div class="form-control">
                <label class="label"><span class="label-text">Max Consumers</span></label>
                <input v-model="formData.maxConsumers" type="number" class="input input-bordered font-mono" />
              </div>
              <div class="form-control">
                <label class="label"><span class="label-text">Max Age</span></label>
                <UnitInput v-model="formData.maxAge" label="Max age" :units="DURATION_UNITS" :none="0" default-unit="Days" />
                <label class="label"><span class="label-text-alt">With a size and an age, whichever is reached first applies</span></label>
              </div>
              <div class="form-control">
                <label class="label"><span class="label-text">Duplicate Window</span></label>
                <UnitInput v-model="formData.duplicateWindow" label="Duplicate window" :units="DURATION_UNITS" :none="0" default-unit="Minutes" placeholder="Server default" />
              </div>
              <p class="text-[10px] text-base-content/50 italic px-1">-1 = Unlimited</p>
            </div>
          </BaseCard>
        </div>
      </div>

      <div class="flex flex-col sm:flex-row justify-end gap-2 sm:gap-4">
        <button type="button" @click="router.back()" class="btn btn-ghost order-2 sm:order-1" :disabled="loading">Cancel</button>
        <button type="submit" class="btn btn-primary order-1 sm:order-2" :disabled="loading">
          <span v-if="loading" class="loading loading-spinner"></span>
          <span v-else>{{ isEdit ? 'Update' : 'Create' }} Stream</span>
        </button>
      </div>
    </form>
  </div>
</template>
