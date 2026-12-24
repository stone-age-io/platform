// @vitest-environment jsdom
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { copyToClipboard } from './clipboard'
import { useToast } from '@/composables/useToast'

const { toasts, clear } = useToast()
const shown = () => toasts.value.map(t => `${t.type}: ${t.message}`)

// jsdom has neither of these, so each test supplies the browser it needs.
const setClipboard = (value: unknown) =>
  Object.defineProperty(navigator, 'clipboard', { value, configurable: true })
const setExecCommand = (value: unknown) =>
  Object.defineProperty(document, 'execCommand', { value, configurable: true })

describe('copyToClipboard', () => {
  beforeEach(clear)
  afterEach(() => {
    setClipboard(undefined)
    setExecCommand(undefined)
    document.body.innerHTML = ''
  })

  it('uses the clipboard API when the browser offers it', async () => {
    const writeText = vi.fn().mockResolvedValue(undefined)
    setClipboard({ writeText })
    await copyToClipboard('secret', 'Password')
    expect(writeText).toHaveBeenCalledWith('secret')
    expect(shown()).toEqual(['success: Password copied'])
  })

  it('reports a refused copy instead of claiming success', async () => {
    setClipboard({ writeText: vi.fn().mockRejectedValue(new Error('denied')) })
    await copyToClipboard('secret', 'Password')
    expect(shown()).toEqual(['error: Failed to copy'])
  })

  it('copies over plain HTTP, tidies up and gives focus back', async () => {
    document.body.innerHTML = '<button>Copy</button>'
    const button = document.querySelector('button')!
    button.focus()
    let copied = ''
    setExecCommand(() => {
      const area = document.activeElement as HTMLTextAreaElement
      copied = area.value.slice(area.selectionStart, area.selectionEnd)
      return true
    })
    await copyToClipboard('line one\nline two', 'Credentials')
    expect(copied).toBe('line one\nline two')
    expect(shown()).toEqual(['success: Credentials copied'])
    expect(document.querySelector('textarea')).toBeNull()
    expect(document.activeElement).toBe(button)
  })

  it('reports a failure over plain HTTP too', async () => {
    setExecCommand(() => false)
    await copyToClipboard('secret', 'Password')
    expect(shown()).toEqual(['error: Failed to copy'])
    expect(document.querySelector('textarea')).toBeNull()
  })
})
