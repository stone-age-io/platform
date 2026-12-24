<script setup lang="ts">
import { UserIcon } from '@lucide/vue'
import { ref, onMounted } from 'vue'
import { useRouter, useRoute } from 'vue-router'
import { useAuthStore } from '@/stores/auth'
import { useToast } from '@/composables/useToast'
import { pb } from '@/utils/pb'

const router = useRouter()
const route = useRoute()
const authStore = useAuthStore()
const toast = useToast()

const token = ref('')
const emailParam = ref('')

const loading = ref(false)
const mode = ref<'register' | 'login'>('register')

const form = ref({
  email: '',
  password: '',
  passwordConfirm: '',
  name: ''
})

onMounted(() => {
  const t = route.query.token as string
  if (t) token.value = t
  
  const e = route.query.email as string
  if (e) {
    emailParam.value = e
    form.value.email = e
  }

})

async function executeAccept() {
  // hooks/invites.go
  const res = await pb.send<{ organization?: string }>('/api/org/invites/accept', {
    method: 'POST',
    body: { token: token.value },
  })

  await authStore.loadMemberships()

  // Absent when the caller was already a member; then stay where they are.
  if (res.organization) {
    await authStore.switchOrganization(res.organization)
  }
}

async function handleAction() {
  if (!token.value) {
    toast.error('Missing invitation token')
    return
  }

  loading.value = true
  
  try {
    // Already signed in
    if (authStore.isAuthenticated) {
      await executeAccept()
      toast.success('Invitation accepted!')
      router.push('/')
      return
    }

    // New account
    if (mode.value === 'register') {
      if (form.value.password !== form.value.passwordConfirm) {
        throw new Error('Passwords do not match')
      }

      await pb.collection('users').create({
        email: form.value.email,
        password: form.value.password,
        passwordConfirm: form.value.passwordConfirm,
        name: form.value.name,
        emailVisibility: true,
      })

      await authStore.login(form.value.email, form.value.password)
      
      await executeAccept()
      
      toast.success('Account created and joined!')
      router.push('/')
    } 
    
    // Existing account
    else {
      await authStore.login(form.value.email, form.value.password)
      
      await executeAccept()
      
      toast.success('Welcome back! Invitation accepted.')
      router.push('/')
    }

  } catch (err: any) {
    console.error(err)
    toast.error(err.data?.message || err.message || 'Action failed')
  } finally {
    loading.value = false
  }
}
</script>

<template>
  <div class="min-h-screen flex items-center justify-center bg-base-200 p-4">
    <div class="card w-full max-w-md bg-base-100 shadow-xl border border-base-300">
      <div class="card-body">
        
        <!-- Header -->
        <div class="text-center mb-6">
          <h2 class="text-2xl font-bold">You've been invited!</h2>
          <p class="text-sm opacity-60 mt-1">
            Accept the invitation to join the organization.
          </p>
        </div>

        <!-- Manual token entry when the link carried none -->
        <div v-if="!route.query.token" class="form-control mb-4">
          <label class="label" for="invite-token"><span class="label-text">Invitation Token</span></label>
          <input id="invite-token" v-model="token" type="text" autocomplete="off" class="input input-bordered font-mono" placeholder="Paste token here..." />
        </div>

        <!-- STATE 1: ALREADY LOGGED IN -->
        <div v-if="authStore.isAuthenticated" class="text-center">
          <div class="alert alert-info shadow-sm mb-6 text-left text-sm">
            <UserIcon :size="16" class="inline-block shrink-0 mr-2" />
            <div>
              Logged in as <strong>{{ authStore.user?.email }}</strong>
            </div>
          </div>
          <button 
            @click="handleAction" 
            class="btn btn-primary w-full" 
            :disabled="loading || !token"
          >
            <span v-if="loading" class="loading loading-spinner"></span>
            Join Organization
          </button>
          <div class="divider text-xs text-base-content/50">OR</div>
          <button @click="authStore.logout()" class="btn btn-ghost btn-sm">
            Log out to use a different account
          </button>
        </div>

        <!-- STATE 2: NOT LOGGED IN (Auth Forms) -->
        <div v-else>
          <div role="tablist" class="tabs tabs-boxed mb-6">
            <a role="tab" class="tab" :class="{ 'tab-active': mode === 'register' }" @click="mode = 'register'">Create Account</a>
            <a role="tab" class="tab" :class="{ 'tab-active': mode === 'login' }" @click="mode = 'login'">Log In</a>
          </div>

          <form @submit.prevent="handleAction" class="space-y-4">
            
            <div class="form-control">
              <label class="label" for="invite-email"><span class="label-text">Email</span></label>
              <input 
                id="invite-email"
                v-model="form.email" 
                type="email" 
                autocomplete="username"
                class="input input-bordered" 
                required 
                :readonly="!!emailParam && mode === 'register'" 
              />
            </div>

            <div v-if="mode === 'register'" class="form-control">
              <label class="label" for="invite-name"><span class="label-text">Full Name</span></label>
              <input id="invite-name" v-model="form.name" type="text" autocomplete="name" class="input input-bordered" required placeholder="John Doe" />
            </div>

            <div class="form-control">
              <label class="label" for="invite-password"><span class="label-text">Password</span></label>
              <input id="invite-password" v-model="form.password" type="password" :autocomplete="mode === 'register' ? 'new-password' : 'current-password'" class="input input-bordered" required minlength="8" />
            </div>

            <div v-if="mode === 'register'" class="form-control">
              <label class="label" for="invite-confirm"><span class="label-text">Confirm Password</span></label>
              <input id="invite-confirm" v-model="form.passwordConfirm" type="password" autocomplete="new-password" class="input input-bordered" required />
            </div>

            <div class="form-control mt-6">
              <button type="submit" class="btn btn-primary w-full" :disabled="loading || !token">
                <span v-if="loading" class="loading loading-spinner"></span>
                {{ mode === 'register' ? 'Register & Accept' : 'Log In & Accept' }}
              </button>
            </div>
          </form>
        </div>

      </div>
    </div>
  </div>
</template>
