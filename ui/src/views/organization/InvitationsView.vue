<script setup lang="ts">
import { CopyIcon, Eye, EyeOff, Mail, SearchX } from '@lucide/vue'
import { ref, computed, onMounted } from 'vue'
import { useListUrl } from '@/composables/useListUrl'
import { usePagination } from '@/composables/usePagination'
import { useServerSearch } from '@/composables/useServerSearch'
import { useAuthStore } from '@/stores/auth'
import { useToast } from '@/composables/useToast'
import { useConfirm } from '@/composables/useConfirm'
import { pb } from '@/utils/pb'
import { formatRelativeTime } from '@/utils/format'
import type { Invitation, Organization } from '@/types/pocketbase'
import type { Column } from '@/components/ui/ResponsiveList.vue'
import BaseCard from '@/components/ui/BaseCard.vue'
import ResponsiveList from '@/components/ui/ResponsiveList.vue'
import ListPager from '@/components/ui/ListPager.vue'
import RecordPicker from '@/components/common/RecordPicker.vue'
import type { PickerOption } from '@/types/picker'

const authStore = useAuthStore()
const toast = useToast()
const { confirm } = useConfirm()

const { searchQuery, sort, page } = useListUrl('-created', loadInvitations)

const {
  items: invitations,
  totalPages,
  totalItems,
  loading,
  error,
  load,
  nextPage,
  prevPage,
} = usePagination<Invitation>('invites', 20, page)

// For operators, who may invite into any organization.
const allOrganizations = ref<Organization[]>([])

// `code` is globally unique and tells similarly-named tenants apart.
const organizationOptions = computed<PickerOption[]>(() =>
  allOrganizations.value.map(o => ({ id: o.id, label: o.name, sublabel: o.code }))
)
const loadingOrgs = ref(false)

const showInviteForm = ref(false)
const inviteForm = ref({
  email: '',
  role: 'member' as 'admin' | 'member',
  organization: '' as string, // For operators to select target org
})
const submitting = ref(false)

const deleting = ref(false)

async function loadOrganizations() {
  if (!authStore.isOperator) return
  loadingOrgs.value = true
  try {
    allOrganizations.value = await pb.collection('organizations').getFullList<Organization>({
      sort: 'name',
    })
    if (authStore.currentOrgId && !inviteForm.value.organization) {
      inviteForm.value.organization = authStore.currentOrgId
    }
  } catch (err) {
    console.error('Failed to load organizations:', err)
    toast.error('Failed to load organizations')
  } finally {
    loadingOrgs.value = false
  }
}

// Server-side, so a match beyond the current page is found.
const { filter: searchFilter } = useServerSearch(
  searchQuery,
  ['email', 'role', 'invited_by.name', 'invited_by.email'],
  loadInvitations,
)

// Pass this to every usePagination call, the pager included, or page two
// loses the filter and sort.
const queryOptions = computed(() => ({
  filter: searchFilter.value,
  expand: 'invited_by',
  sort: sort.value,
}))

function onSort(next: string) {
  sort.value = next
  loadInvitations()
}

const visibleTokens = ref<Record<string, boolean>>({})

const columns: Column<Invitation>[] = [
  {
    key: 'email',
    sortable: 'email',
    label: 'Email',
    mobileLabel: 'Email',
  },
  {
    key: 'token',
    cardWide: true,
    label: 'Token',
    mobileLabel: 'Token',
  },
  {
    key: 'role',
    sortable: 'role',
    width: '7rem',
    label: 'Role',
    mobileLabel: 'Role',
    format: (value) => value.charAt(0).toUpperCase() + value.slice(1),
  },
  {
    key: 'expand.invited_by.name',
    cardWide: true,
    sortable: 'invited_by.name',
    label: 'Invited By',
    mobileLabel: 'Invited By',
  },
  {
    key: 'expires_at',
    sortable: 'expires_at',
    label: 'Expires',
    mobileLabel: 'Expires',
    format: (value) => value ? formatRelativeTime(value) : 'Never',
  },
]

function isExpired(invite: Invitation): boolean {
  if (!invite.expires_at) return false
  return new Date(invite.expires_at) < new Date()
}

function toggleToken(id: string) {
  visibleTokens.value[id] = !visibleTokens.value[id]
}

async function copyToken(token?: string) {
  if (!token) return
  try {
    await navigator.clipboard.writeText(token)
    toast.success('Token copied to clipboard')
  } catch (err) {
    toast.error('Failed to copy token')
  }
}

// The API rules scope the list to the current organization.
async function loadInvitations() {
  await load(queryOptions.value)
}

async function handleSendInvite() {
  if (!inviteForm.value.email.trim()) {
    toast.error('Email is required')
    return
  }

  const targetOrgId = authStore.isOperator
    ? inviteForm.value.organization
    : authStore.currentOrgId

  if (!targetOrgId) {
    toast.error('Please select an organization')
    return
  }

  submitting.value = true

  try {
    // The server sends the email on create (hooks/invites.go).
    await pb.collection('invites').create({
      email: inviteForm.value.email,
      role: inviteForm.value.role,
      organization: targetOrgId,
      invited_by: authStore.user?.id,
    })

    toast.success('Invitation sent!')

    inviteForm.value.email = ''
    inviteForm.value.role = 'member'
    if (authStore.isOperator && authStore.currentOrgId) {
      inviteForm.value.organization = authStore.currentOrgId
    }
    showInviteForm.value = false

    await loadInvitations()
  } catch (err: any) {
    toast.error(err.message || 'Failed to send invitation')
  } finally {
    submitting.value = false
  }
}

async function handleResend(invite: Invitation) {
  try {
    // The server mints a fresh token and expiry, then re-sends (hooks/invites.go).
    await pb.collection('invites').update(invite.id, {
      resend_invite: true,
    })
    
    toast.success('Invitation resent!')
    await loadInvitations()
  } catch (err: any) {
    toast.error(err.message || 'Failed to resend invitation')
  }
}

async function handleDelete(invite: Invitation) {
  const confirmed = await confirm({
    title: 'Revoke Invitation',
    message: `Are you sure you want to revoke the invitation for ${invite.email}?`,
    details: 'The invitation link will no longer be valid.',
    confirmText: 'Revoke',
    variant: 'warning'
  })
  if (!confirmed) return

  deleting.value = true
  try {
    await pb.collection('invites').delete(invite.id)
    toast.success('Invitation revoked')
    await loadInvitations()
  } catch (err: any) {
    toast.error(err.message || 'Failed to revoke invitation')
  } finally {
    deleting.value = false
  }
}

onMounted(() => {
  loadInvitations()
  loadOrganizations()
})
</script>

<template>
  <div class="space-y-6">
    <!-- Header -->
    <div class="flex flex-col sm:flex-row justify-between items-start sm:items-center gap-4">
      <div>
        <h1 class="text-3xl font-bold">Invitations</h1>
        <p class="text-base-content/70 mt-1">
          Invite new members to {{ authStore.currentOrg?.name }}
        </p>
      </div>
      <button 
        @click="showInviteForm = !showInviteForm"
        class="btn btn-primary w-full sm:w-auto"
      >
        <Mail :size="18" class="inline-block shrink-0" />
        <span>{{ showInviteForm ? 'Cancel' : 'Send Invitation' }}</span>
      </button>
    </div>
    
    <!-- Invite Form -->
    <BaseCard v-if="showInviteForm" title="Send New Invitation">
      <form @submit.prevent="handleSendInvite" class="space-y-4">
        <!-- Organization (Operators only) -->
        <div v-if="authStore.isOperator" class="form-control">
          <label class="label">
            <span class="label-text">Organization *</span>
          </label>
          <RecordPicker
            v-model="inviteForm.organization"
            :options="organizationOptions"
            title="Organization"
            placeholder="Select organization..."
            :disabled="submitting || loadingOrgs"
            empty-text="No organizations found."
          />
          <label class="label">
            <span class="label-text-alt">
              As an operator, you can invite users to any organization
            </span>
          </label>
        </div>

        <!-- Email -->
        <div class="form-control">
          <label class="label">
            <span class="label-text">Email Address *</span>
          </label>
          <input
            v-model="inviteForm.email"
            type="email"
            placeholder="colleague@example.com"
            class="input input-bordered"
            required
            :disabled="submitting"
          />
        </div>
        
        <!-- Role -->
        <div class="form-control">
          <label class="label">
            <span class="label-text">Role *</span>
          </label>
          <select 
            v-model="inviteForm.role" 
            class="select select-bordered"
            :disabled="submitting"
          >
            <option value="member">Member</option>
            <option value="admin">Admin</option>
            <option value="viewer">Read Only</option>
            <option value="dashboard">Dashboard Only</option>
          </select>
          <label class="label">
            <span class="label-text-alt">
              Admins can manage members. Read-only users browse things and locations without changing them. Dashboard-only users see the Visualizer and nothing else.
            </span>
          </label>
        </div>
        
        <!-- Submit -->
        <div class="flex flex-col-reverse sm:flex-row gap-2">
          <button 
            type="button"
            @click="showInviteForm = false"
            class="btn btn-ghost"
            :disabled="submitting"
          >
            Cancel
          </button>
          <button 
            type="submit"
            class="btn btn-primary"
            :disabled="submitting"
          >
            <span v-if="submitting" class="loading loading-spinner"></span>
            <span v-else>Send Invitation</span>
          </button>
        </div>
      </form>
    </BaseCard>
    
    <!-- Search -->
    <div class="form-control">
      <input 
        v-model="searchQuery"
        type="text"
        placeholder="Search by email, role, or who invited..."
        class="input input-bordered w-full"
      />
    </div>
    
    <!-- Loading State -->
    <div v-if="loading && invitations.length === 0" class="flex justify-center p-12">
      <span class="loading loading-spinner loading-lg"></span>
    </div>

    <!-- Error State -->
    <BaseCard v-else-if="error && invitations.length === 0">
      <div class="text-center py-12">
        <span class="text-6xl">&#9888;</span>
        <h3 class="text-xl font-bold mt-4">Failed to load invitations</h3>
        <p class="text-base-content/70 mt-2">{{ error }}</p>
        <button @click="loadInvitations" class="btn btn-primary mt-4">Retry</button>
      </div>
    </BaseCard>

    <!-- Empty State -->
    <BaseCard v-else-if="invitations.length === 0 && !searchQuery">
      <div class="text-center py-12">
        <Mail :size="48" :stroke-width="1.5" class="mx-auto text-base-content/30" />
        <h3 class="text-xl font-bold mt-4">No pending invitations</h3>
        <p class="text-base-content/70 mt-2">
          Send an invitation to add new members to your organization
        </p>
        <button 
          @click="showInviteForm = true"
          class="btn btn-primary mt-4"
        >
          Send Invitation
        </button>
      </div>
    </BaseCard>
    
    <!-- No Search Results -->
    <BaseCard v-else-if="invitations.length === 0">
      <div class="text-center py-12">
        <SearchX :size="48" :stroke-width="1.5" class="mx-auto text-base-content/30" />
        <h3 class="text-xl font-bold mt-4">No matching invitations</h3>
        <button @click="searchQuery = ''" class="btn btn-ghost mt-4">
          Clear Search
        </button>
      </div>
    </BaseCard>
    
    <!-- Responsive List -->
    <BaseCard v-else :no-padding="true">
      <ResponsiveList 
        :sort="sort"
        @update:sort="onSort"
        :items="invitations" 
        :columns="columns" 
        :loading="loading"
        :clickable="false"
      >
        <template #cell-email="{ item }">
          <div>
            <div class="font-medium">
              {{ item.email }}
            </div>
            <div v-if="isExpired(item)" class="mt-1">
              <span class="badge badge-error badge-sm">Expired</span>
            </div>
          </div>
        </template>
        
        <template #card-email="{ item }">
          <div>
            <div class="font-semibold text-base">
              {{ item.email }}
            </div>
            <div v-if="isExpired(item)" class="mt-1">
              <span class="badge badge-error badge-sm">Expired</span>
            </div>
          </div>
        </template>

        <template #cell-token="{ item }">
          <div class="flex items-center gap-2">
            <div class="font-mono text-xs bg-base-200 px-2 py-1 rounded min-w-[8rem] text-center select-all">
              {{ visibleTokens[item.id] ? item.token : '••••••••••••••••' }}
            </div>
            <div class="join">
              <button 
                @click="toggleToken(item.id)" 
                class="btn btn-ghost btn-xs join-item"
                :title="visibleTokens[item.id] ? 'Hide' : 'Show'"
              >
                <component :is="visibleTokens[item.id] ? EyeOff : Eye" :size="14" />
              </button>
              <button 
                @click="copyToken(item.token)" 
                class="btn btn-ghost btn-xs join-item"
                title="Copy"
              >
                <CopyIcon :size="16" class="inline-block shrink-0" />
              </button>
            </div>
          </div>
        </template>

        <template #card-token="{ item }">
          <div class="flex items-center gap-2">
            <div class="font-mono text-xs bg-base-200 px-2 py-1 rounded break-all select-all">
              {{ visibleTokens[item.id] ? item.token : '••••••••••••••••' }}
            </div>
            <button @click="toggleToken(item.id)" class="btn btn-ghost btn-xs">
              <component :is="visibleTokens[item.id] ? EyeOff : Eye" :size="14" />
            </button>
            <button @click="copyToken(item.token)" class="btn btn-ghost btn-xs">
              <CopyIcon :size="16" class="inline-block shrink-0" />
            </button>
          </div>
        </template>
        
        <template #cell-role="{ item }">
          <span 
            class="badge badge-sm"
            :class="item.role === 'admin' ? 'badge-primary' : 'badge-ghost'"
          >
            {{ item.role.charAt(0).toUpperCase() + item.role.slice(1) }}
          </span>
        </template>

        <template #cell-expires_at="{ item }">
          <span 
            :class="{ 'text-error': isExpired(item) }"
            class="text-sm"
          >
            {{ item.expires_at ? formatRelativeTime(item.expires_at) : 'Never' }}
          </span>
        </template>
        
        <!-- Actions -->
        <template #actions="{ item }">
          <button 
            @click="handleResend(item)"
            class="btn btn-xs"
            :disabled="!isExpired(item)"
            :title="isExpired(item) ? 'Resend invitation' : 'Cannot resend active invitation'"
          >
            Resend
          </button>
          <button 
            @click="handleDelete(item)" 
            class="btn btn-xs text-error"
            :disabled="deleting"
          >
            Revoke
          </button>
        </template>
      </ResponsiveList>
      
      <!-- Pagination -->
      <ListPager
        :page="page"
        :total-pages="totalPages"
        :shown="invitations.length"
        :total="totalItems"
        noun="invitations"
        :loading="loading"
        @prev="prevPage(queryOptions)"
        @next="nextPage(queryOptions)"
      />
    </BaseCard>
  </div>
</template>
