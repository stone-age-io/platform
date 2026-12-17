import { useNatsStore } from '@/stores/nats'
import { useWidgetDataStore } from '@/stores/widgetData'
import { useToast } from '@/composables/useToast'
import type { Subscription } from '@nats-io/nats-core'
import { 
  jetstream, 
  jetstreamManager,
  type ConsumerMessages
} from '@nats-io/jetstream'
import { decodeBytes, isBinary } from '@/utils/encoding'
import { formatBytes } from '@/utils/format'
import { parseDurationMs } from '@/utils/duration'
import { extractJsonPath } from '@/utils/jsonPath'
import { messageTimestamp } from '@/utils/timestamp'
import { isSystemSubject, sweepsSystemSubjects } from '@/utils/systemSubjects'
import type { DataSourceConfig } from '@/types/dashboard'

/**
 * Shared NATS subscriptions for dashboard widgets, core and JetStream.
 *
 * JetStream uses ordered consumers (js.consumers.get() with no name): stateless
 * on the server, so a refresh simply makes a new one. SDK v3 option keys use
 * underscores ('deliver_policy', 'filter_subjects').
 */

// Per listener, not per subscription: core subscriptions are shared by
// subject, so two widgets on `>` can share one and disagree about this.
interface WidgetListener {
  widgetId: string
  jsonPath?: string
  timestampPath?: string
  hideSystemSubjects: boolean
  /** Deliver the payload's bytes undecoded (the image widget). */
  bytes: boolean
}

interface SubscriptionRef {
  key: string
  subject: string
  natsSubscription?: Subscription 
  iterator?: ConsumerMessages
  listeners: Map<string, WidgetListener>
  isActive: boolean
  isJetStream: boolean
  config: DataSourceConfig
  initPromise?: Promise<void>
  lastError?: string
}

interface QueuedMessage {
  widgetId: string
  value: any
  raw: any
  subject?: string
  timestamp: number
  seq?: number
}

interface SubscriptionStats {
  messagesReceived: number
  messagesDropped: number
  lastDropTime: number | null
  subscriptionErrors: number
}

const MAX_QUEUE_SIZE = 5000 

export function useSubscriptionManager() {
  const natsStore = useNatsStore()
  const dataStore = useWidgetDataStore()
  const toast = useToast()
  
  const subscriptions = new Map<string, SubscriptionRef>()
  const stats: SubscriptionStats = {
    messagesReceived: 0,
    messagesDropped: 0,
    lastDropTime: null,
    subscriptionErrors: 0
  }
  
  const messageQueue: QueuedMessage[] = []
  let flushPending = false
  let reconnectListenerAttached = false
  let closeListenerAttached = false
  
  // --- Message Queue (Batching for Performance) ---
  function flushQueue() {
    if (messageQueue.length === 0) {
      flushPending = false
      return
    }
    const batch = [...messageQueue]
    messageQueue.length = 0
    dataStore.batchAddMessages(batch)
    requestAnimationFrame(flushQueue)
  }
  
  function queueMessage(widgetId: string, value: any, raw: any, subject?: string, timestamp: number = Date.now(), seq?: number) {
    stats.messagesReceived++
    if (messageQueue.length >= MAX_QUEUE_SIZE) {
      const dropCount = 1000
      messageQueue.splice(0, dropCount)
      stats.messagesDropped += dropCount
      stats.lastDropTime = Date.now()
    }
    messageQueue.push({ widgetId, value, raw, subject, timestamp, seq })
    if (!flushPending) {
      flushPending = true
      requestAnimationFrame(flushQueue)
    }
  }

  // --- Helpers ---
  function calculateStartTime(windowStr: string | undefined): string {
    const ms = parseDurationMs(windowStr) ?? 5 * 60 * 1000 // Default 5m
    return new Date(Date.now() - ms).toISOString()
  }

  function getSubscriptionKey(widgetId: string, config: DataSourceConfig): string {
    if (config.useJetStream) return `js:${widgetId}:${config.subject}`
    return `core:${config.subject}`
  }

  // --- Event Listeners ---
  function ensureReconnectListener() {
    if (reconnectListenerAttached) return
    window.addEventListener('nats:reconnected', handleReconnect)
    window.addEventListener('nats:disconnected', handleDisconnect)
    reconnectListenerAttached = true
  }

  function ensureCloseListener() {
    if (closeListenerAttached) return
    window.addEventListener('nats:closed', handleClose)
    closeListenerAttached = true
  }

  function handleDisconnect() {
    for (const subRef of subscriptions.values()) subRef.isActive = false
  }

  function handleClose() {
    for (const subRef of subscriptions.values()) cleanupSubscription(subRef)
    subscriptions.clear()
  }

  async function handleReconnect() {
    const subsToRefresh = Array.from(subscriptions.entries())
    let failedCount = 0
    for (const [key, subRef] of subsToRefresh) {
      if (subRef.listeners.size === 0) {
        subscriptions.delete(key)
        continue
      }
      cleanupSubscription(subRef)
      try {
        await createSubscription(subRef)
      } catch (err) {
        console.error(`[SubMgr] Failed to refresh ${subRef.subject}:`, err)
        subRef.lastError = String(err)
        stats.subscriptionErrors++
        failedCount++
      }
    }
    // Say so, or those widgets just stop updating. One toast per reconnect.
    if (failedCount > 0) {
      toast.error(`Failed to restore ${failedCount} widget subscription${failedCount === 1 ? '' : 's'} after reconnect`)
    }
  }

  // --- Lifecycle ---
  async function subscribe(widgetId: string, config: DataSourceConfig, jsonPath?: string, timestampPath?: string, bytes = false) {
    if (!natsStore.nc) return
    const subject = config.subject
    if (!subject) return
    
    ensureReconnectListener()
    ensureCloseListener()
    
    const key = getSubscriptionKey(widgetId, config)
    const listener: WidgetListener = {
      widgetId, jsonPath, timestampPath, bytes,
      hideSystemSubjects: !!config.hideSystemSubjects && sweepsSystemSubjects(subject),
    }
    let subRef = subscriptions.get(key)
    
    if (subRef) {
      if (subRef.initPromise) {
        try { await subRef.initPromise } catch { 
          subscriptions.delete(key)
          subRef = undefined
        }
      }
      subRef = subscriptions.get(key)
      if (subRef) {
        const isDead = !subRef.isActive || (!subRef.isJetStream && subRef.natsSubscription?.isClosed())
        if (isDead) {
          cleanupSubscription(subRef)
          subscriptions.delete(key)
        } else {
          subRef.listeners.set(widgetId, listener)
          return
        }
      }
    }
    
    const newSubRef: SubscriptionRef = {
      key, subject,
      listeners: new Map([[widgetId, listener]]),
      isActive: true,
      isJetStream: !!config.useJetStream,
      config: { ...config },
    }
    
    subscriptions.set(key, newSubRef)
    newSubRef.initPromise = createSubscription(newSubRef)
    
    try {
      await newSubRef.initPromise
    } catch (err) {
      console.error(`[SubMgr] Subscription failed: ${subject}`, err)
      newSubRef.lastError = String(err)
      stats.subscriptionErrors++
    } finally {
      newSubRef.initPromise = undefined
    }
  }

  async function createSubscription(subRef: SubscriptionRef): Promise<void> {
    if (subRef.config.useJetStream) {
      await createJetStreamSubscription(subRef)
    } else {
      await createCoreSubscription(subRef)
    }
  }

  async function createCoreSubscription(subRef: SubscriptionRef): Promise<void> {
    if (!natsStore.nc) throw new Error('Not connected')
    const natsSub = natsStore.nc.subscribe(subRef.subject)
    subRef.natsSubscription = natsSub
    subRef.isActive = true
    processCoreMessages(subRef)
  }

  async function createJetStreamSubscription(subRef: SubscriptionRef): Promise<void> {
    if (!natsStore.nc) throw new Error('Not connected')
    
    const js = jetstream(natsStore.nc)
    const jsm = await jetstreamManager(natsStore.nc)
    const config = subRef.config

    try {
      const streamName = await jsm.streams.find(subRef.subject)

      const consumerOpts: any = {
        filter_subjects: [subRef.subject],
      }

      switch (config.deliverPolicy) {
        case 'all': consumerOpts.deliver_policy = 'all'; break
        case 'last': consumerOpts.deliver_policy = 'last'; break
        case 'new': consumerOpts.deliver_policy = 'new'; break
        case 'last_per_subject': consumerOpts.deliver_policy = 'last_per_subject'; break
        case 'by_start_time':
          consumerOpts.deliver_policy = 'by_start_time'
          consumerOpts.opt_start_time = calculateStartTime(config.timeWindow)
          break
        default: consumerOpts.deliver_policy = 'last'
      }

      // No name: an ordered consumer.
      const consumer = await js.consumers.get(streamName, consumerOpts)
      const messages = await consumer.consume()
      
      subRef.iterator = messages
      subRef.isActive = true
      
      processJetStreamMessages(subRef)
    } catch (err: any) {
      const errorMsg = `JetStream Error: ${err.message}`
      subRef.lastError = errorMsg
      for (const listener of subRef.listeners.values()) {
        queueMessage(listener.widgetId, null, { error: errorMsg }, subRef.subject)
      }
      throw err
    }
  }

  function unsubscribe(widgetId: string, config: DataSourceConfig) {
    if (!config.subject) return
    const key = getSubscriptionKey(widgetId, config)
    const subRef = subscriptions.get(key)
    if (!subRef) return
    subRef.listeners.delete(widgetId)
    if (subRef.listeners.size === 0) {
      cleanupSubscription(subRef)
      subscriptions.delete(key)
    }
  }

  // --- Processing ---
  async function processCoreMessages(subRef: SubscriptionRef) {
    if (!subRef.natsSubscription) return
    try {
      for await (const msg of subRef.natsSubscription) {
        if (!subRef.isActive) break
        dispatchMessage(subRef, msg.data, msg.subject)
      }
    } catch (err) {
      if (subRef.isActive) subRef.isActive = false
    }
  }

  async function processJetStreamMessages(subRef: SubscriptionRef) {
    if (!subRef.iterator) return
    try {
      for await (const msg of subRef.iterator) {
        if (!subRef.isActive) break
        // msg.time is when JetStream stored it, so a replay keeps its spacing.
        dispatchMessage(subRef, msg.data, msg.subject, msg.time.getTime(), msg.seq)
      }
    } catch (err) {
      if (subRef.isActive) subRef.isActive = false
    }
  }

  function dispatchMessage(subRef: SubscriptionRef, rawData: Uint8Array, subject: string, storedAt?: number, seq?: number) {
    let data: any
    try {
      if (isBinary(rawData)) {
        data = `[binary, ${formatBytes(rawData.byteLength)}]`
      } else {
        const text = decodeBytes(rawData)
        try { data = JSON.parse(text) } catch { data = text }
      }
    } catch { return }

    const receivedAt = Date.now()
    const system = isSystemSubject(subject)
    for (const listener of subRef.listeners.values()) {
      if (system && listener.hideSystemSubjects) continue
      if (listener.bytes) {
        queueMessage(listener.widgetId, rawData, null, subject, storedAt ?? receivedAt, seq)
        continue
      }
      try {
        let value = data
        if (listener.jsonPath) {
          value = extractJsonPath(data, listener.jsonPath)
        }
        const ts = messageTimestamp(data, listener.timestampPath, storedAt, receivedAt)
        queueMessage(listener.widgetId, value, data, subject, ts, seq)
      } catch { /* ignore */ }
    }
  }

  function cleanupSubscription(subRef: SubscriptionRef) {
    subRef.isActive = false
    if (subRef.natsSubscription) {
      try { subRef.natsSubscription.unsubscribe() } catch {}
      subRef.natsSubscription = undefined
    }
    if (subRef.iterator) {
      try { subRef.iterator.stop() } catch {}
      subRef.iterator = undefined
    }
  }
  
  function cleanupAll() {
    for (const subRef of subscriptions.values()) cleanupSubscription(subRef)
    subscriptions.clear()
    messageQueue.length = 0
    stats.messagesReceived = 0
    stats.messagesDropped = 0
    stats.lastDropTime = null
    stats.subscriptionErrors = 0
  }

  function getStats() {
    const subscriptionList: any[] = []
    for (const [key, subRef] of subscriptions.entries()) {
      subscriptionList.push({
        key, subject: subRef.subject,
        listenerCount: subRef.listeners.size,
        isActive: subRef.isActive,
        type: subRef.isJetStream ? 'JetStream (Ordered)' : 'Core',
        error: subRef.lastError || null
      })
    }
    return {
      subscriptionCount: subscriptions.size,
      queueSize: messageQueue.length,
      maxQueueSize: MAX_QUEUE_SIZE,
      messagesReceived: stats.messagesReceived,
      messagesDropped: stats.messagesDropped,
      lastDropTime: stats.lastDropTime,
      subscriptionErrors: stats.subscriptionErrors,
      subscriptions: subscriptionList,
    }
  }
  
  function isSubscribed(widgetId: string, config: DataSourceConfig): boolean {
    const key = getSubscriptionKey(widgetId, config)
    const subRef = subscriptions.get(key)
    return !!subRef && subRef.listeners.has(widgetId)
  }
  
  return { subscribe, unsubscribe, cleanupAll, extractJsonPath, getStats, isSubscribed }
}

let managerInstance: ReturnType<typeof useSubscriptionManager> | null = null
export function getSubscriptionManager(): ReturnType<typeof useSubscriptionManager> {
  if (!managerInstance) managerInstance = useSubscriptionManager()
  return managerInstance
}
