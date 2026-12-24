import { useToast } from '@/composables/useToast'

/**
 * Copy text and say whether it worked. A failed copy must say so: the operator
 * is about to paste a key, or close the only dialog that shows a password.
 */
export async function copyToClipboard(text: string, label: string): Promise<void> {
  const toast = useToast()
  try {
    // Browsers offer navigator.clipboard only on HTTPS and localhost.
    if (navigator.clipboard) await navigator.clipboard.writeText(text)
    else copyWithSelection(text)
    toast.success(`${label} copied`)
  } catch {
    toast.error('Failed to copy')
  }
}

/** The old way, for a console served over plain HTTP. */
function copyWithSelection(text: string) {
  const previous = document.activeElement as HTMLElement | null
  const area = document.createElement('textarea')
  area.value = text
  area.style.position = 'fixed'
  area.style.left = '-9999px'
  document.body.appendChild(area)
  area.focus()
  area.select()
  try {
    if (!document.execCommand('copy')) throw new Error('Copy refused')
  } finally {
    area.remove()
    previous?.focus()
  }
}
