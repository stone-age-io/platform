<script setup lang="ts">
import { ref, onMounted, watch } from 'vue'
import { useRouter, useRoute } from 'vue-router'
import { useAuthStore } from '@/stores/auth'
import { useBrandingStore } from '@/stores/branding'
import { useToast } from '@/composables/useToast'
import BrandLogo from '@/components/common/BrandLogo.vue'

const router = useRouter()
const route = useRoute()
const authStore = useAuthStore()
const brandingStore = useBrandingStore()
const toast = useToast()

const mode = ref<'login' | 'forgot'>('login')
const loading = ref(false)
const showAdminToggle = ref(false)

const email = ref('')
const password = ref('')
const isSuperAdmin = ref(false)

const checkAdminParam = () => {
  if (route.query.admin === '1' || route.query.admin === 'true') {
    showAdminToggle.value = true
    isSuperAdmin.value = true
  }
}

onMounted(() => {
  checkAdminParam()
  authStore.loadAuthMethods()
})

watch(() => route.query.admin, checkAdminParam)

async function handleLogin() {
  loading.value = true
  try {
    await authStore.login(email.value, password.value, isSuperAdmin.value)
    redirectUser()
  } catch (err: any) {
    toast.error(err.message || 'Login failed')
  } finally {
    loading.value = false
  }
}

async function handleOAuthLogin(provider: string) {
  loading.value = true
  try {
    await authStore.loginWithOAuth2(provider)
    redirectUser()
  } catch (err: any) {
    if (err.isAbort) {
      toast.info('Login cancelled')
    } else {
      toast.error(err.message || 'OAuth login failed')
    }
  } finally {
    loading.value = false
  }
}

function redirectUser() {
  if (authStore.memberships.length === 0 && !authStore.isSuperAdmin) {
    router.push('/accept-invite')
    return
  }

  // ?redirect= comes from the router guard but arrives in a URL anyone can
  // send, so only a relative in-app path is accepted, or this is an open
  // redirect. The '//' check matters: '//evil.test/x' is protocol-relative.
  const target = route.query.redirect
  if (typeof target === 'string' && target.startsWith('/') && !target.startsWith('//')) {
    router.push(target)
    return
  }
  router.push('/')
}

async function handleResetRequest() {
  if (!email.value) {
    toast.error('Please enter your email address')
    return
  }
  
  loading.value = true
  try {
    await authStore.requestPasswordReset(email.value, isSuperAdmin.value)
    toast.success('Password reset email sent! Please check your inbox.')
    mode.value = 'login'
  } catch (err: any) {
    toast.error(err.message || 'Failed to request reset')
  } finally {
    loading.value = false
  }
}

function getProviderLabel(name: string) {
  return `Sign in with ${name.charAt(0).toUpperCase() + name.slice(1)}`
}
</script>

<template>
  <div class="min-h-screen flex items-center justify-center bg-base-200 p-4">
    <div class="card w-full max-w-sm bg-base-100 shadow-xl border border-base-300">
      <div class="card-body">
        
        <!-- App Logo & Title -->
        <div class="flex flex-col items-center mb-6">
          <div class="text-primary mb-2">
            <BrandLogo :size="48" />
          </div>
          <h2 class="text-2xl font-bold tracking-tight">{{ brandingStore.appName }}</h2>
          <p class="text-sm opacity-60">
            {{ mode === 'login' ? 'Sign in to your account' : 'Reset your password' }}
          </p>
        </div>

        <!-- LOGIN MODE -->
        <div v-if="mode === 'login'">
          <form @submit.prevent="handleLogin" class="space-y-4">
            <div class="form-control">
              <label class="label" for="login-email"><span class="label-text">Email</span></label>
              <input id="login-email" v-model="email" type="email" autocomplete="username" placeholder="name@company.com" class="input input-bordered" required />
            </div>
            
            <div class="form-control">
              <label class="label" for="login-password"><span class="label-text">Password</span></label>
              <input id="login-password" v-model="password" type="password" autocomplete="current-password" placeholder="••••••••" class="input input-bordered" required />
            </div>

            <!-- Shown only with ?admin=1 -->
            <div v-if="showAdminToggle" class="form-control bg-base-200 p-3 rounded-lg border border-base-300">
              <label class="label cursor-pointer justify-between">
                <span class="label-text font-bold text-xs uppercase tracking-widest text-base-content/70">Super User</span>
                <input type="checkbox" v-model="isSuperAdmin" class="toggle toggle-primary toggle-sm" />
              </label>
            </div>
            
            <div class="form-control mt-6">
              <button type="submit" class="btn btn-primary w-full" :disabled="loading">
                <span v-if="loading" class="loading loading-spinner"></span>
                <span v-else>{{ isSuperAdmin ? 'Super User Login' : 'Sign In' }}</span>
              </button>
            </div>
          </form>

          <!-- OAuth2: not for superusers -->
          <div v-if="!isSuperAdmin && authStore.authProviders.length > 0" class="mt-6">
            <div class="divider text-xs text-base-content/50">OR</div>
            <div class="flex flex-col gap-3">
              <button 
                v-for="provider in authStore.authProviders" 
                :key="provider.name"
                @click="handleOAuthLogin(provider.name)"
                class="btn btn-outline w-full"
                :disabled="loading"
              >
                <span v-if="loading" class="loading loading-spinner loading-xs"></span>
                <span v-else>{{ getProviderLabel(provider.name) }}</span>
              </button>
            </div>
          </div>

          <div class="text-center mt-4">
            <button type="button" @click="mode = 'forgot'" class="text-xs link link-primary no-underline hover:underline opacity-70 hover:opacity-100 transition-opacity">
              Forgot password?
            </button>
          </div>
        </div>

        <!-- FORGOT PASSWORD MODE -->
        <form v-else @submit.prevent="handleResetRequest" class="space-y-4">
          <div class="form-control">
            <label class="label" for="reset-email"><span class="label-text">Account Email</span></label>
            <input id="reset-email" v-model="email" type="email" autocomplete="username" placeholder="name@company.com" class="input input-bordered" required />
            <label class="label">
              <span class="label-text-alt opacity-70">
                We'll send a password reset link if an account exists.
              </span>
            </label>
          </div>

          <div class="form-control mt-6 space-y-2">
            <button type="submit" class="btn btn-primary w-full" :disabled="loading">
              <span v-if="loading" class="loading loading-spinner"></span>
              <span v-else>Send Reset Link</span>
            </button>
            <button type="button" @click="mode = 'login'" class="btn btn-ghost w-full btn-sm">
              Back to Sign In
            </button>
          </div>
        </form>

      </div>
    </div>
  </div>
</template>
