/**
 * RecorderOrchestrator 主路径的行为测试（模块 6.1：拆分之前先把现有行为钉住）。
 *
 * 不是读源码断言写法，而是真的把一次录音跑完：bridge 换成事件总线（可以发「按下 / 松开 / Esc」），
 * provider 换成可控的假对象，麦克风换成手动喂 PCM 帧的假采集。OverlayService、helpers、
 * 提示词路由这些用真的，这样拆分时它们被搬走也照样受这些测试约束。
 *
 * 断言的是用户能感知到的结果：状态回到哪、历史里记了什么、插没插字、弹的是卡片还是提示、
 * provider 收到了什么调用。拆分前后这些必须原样一致。
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'

type Handler = (payload?: unknown) => void

const h = vi.hoisted(() => {
  const handlers: Record<string, Handler[]> = {}
  const on = (name: string) => (cb: Handler) => {
    ; (handlers[name] ||= []).push(cb)
    return () => { }
  }
  const state = {
    handlers,
    pcm: null as null | ((frame: Int16Array) => void),
    data: null as null | ((buffer: ArrayBuffer) => void),
    probe: {
      editable: true,
      hwnd: '100',
      focusHwnd: '101',
      process: 'notepad.exe',
      probeId: 1,
      verdict: 'editable',
      detail: 'test',
    } as Record<string, unknown>,
    pasteResult: { ok: true, strategy: 'clipboard' } as Record<string, unknown>,
    settings: {} as Record<string, unknown>,
  }
  return { state, on }
})

vi.mock('../../bridge', () => {
  const fn = () => vi.fn(() => Promise.resolve(undefined))
  return {
    presentOverlay: fn(),
    showOverlay: fn(),
    hideOverlay: fn(),
    updateOverlay: fn(),
    setEscapeActionMode: fn(),
    setCardHotkeys: fn(),
    copyText: fn(),
    emit: fn(),
    listen: vi.fn(() => Promise.resolve(() => { })),
    muteSystemOutput: fn(),
    restoreSystemOutput: fn(),
    deleteAudioFile: fn(),
    getClientRuntimeInfo: vi.fn(() => Promise.resolve({ deviceId: 'test' })),
    getRecordingContext: vi.fn(() => Promise.resolve({
      appContext: { processName: 'notepad.exe', windowTitle: 'Untitled', reason: 'test' },
      probe: h.state.probe,
    })),
    getProbeResult: vi.fn(() => Promise.resolve(h.state.probe)),
    pasteText: vi.fn(() => Promise.resolve(h.state.pasteResult)),
    getOverlayHealth: fn(),
    onPTTDown: h.on('ptt-down'),
    onPTTUp: h.on('ptt-up'),
    onPTTToggle: h.on('ptt-toggle'),
    onToggleHandsFree: h.on('hands-free'),
    onToggleTranslate: h.on('translate'),
    onToggleAsk: h.on('ask'),
    onOverlayOpenLink: h.on('open-link'),
    onPTTTimeoutWarning: h.on('timeout-warning'),
    onEscapeAction: h.on('escape'),
    onCardDismissed: h.on('card-dismissed'),
    onCardHotkey: h.on('card-hotkey'),
    notifyCardDismissed: fn(),
  }
})

vi.mock('../../audio', async (importOriginal) => ({
  ...(await importOriginal<Record<string, unknown>>()),
  startCapture: vi.fn(async (
    _mic: unknown,
    onData: (buffer: ArrayBuffer) => void,
    _onVolume: unknown,
    onPcm: (frame: Int16Array) => void,
  ) => {
    h.state.data = onData
    h.state.pcm = onPcm
    return { label: 'Test Mic', deviceId: 'default', groupId: 'g1', devices: [] }
  }),
  stopCapture: vi.fn(async () => {
    h.state.data = null
    h.state.pcm = null
  }),
}))

const provider = vi.hoisted(() => ({
  mode: 'local' as string,
  callbacks: null as null | Record<string, (...args: unknown[]) => void>,
  ready: true,
  stopAccepted: true,
  calls: [] as string[],
  connect: vi.fn(),
  start: vi.fn(),
  stop: vi.fn(),
  cancel: vi.fn(),
  sendAudio: vi.fn(),
  disconnect: vi.fn(),
  isReady: vi.fn(),
}))

vi.mock('../../transcription', () => ({
  getProvider: () => provider,
  MID_SESSION_DISCONNECT_ERROR: 'mid_session_disconnect',
}))
vi.mock('../../transcription/serverAiSource', () => ({ getRuntimeServerAiSource: () => 'managed' }))

const store = vi.hoisted(() => ({
  history: [] as Array<Record<string, unknown>>,
}))
vi.mock('../../store', async (importOriginal) => ({
  ...(await importOriginal<Record<string, unknown>>()),
  getSetting: vi.fn(async (key: string, fallback: unknown) => (key in h.state.settings ? h.state.settings[key] : fallback)),
  addHistory: vi.fn(async (record: Record<string, unknown>) => { store.history.push(record) }),
  updateHistoryRecord: vi.fn(async (id: string, patch: Record<string, unknown>) => {
    const rec = store.history.find((r) => r.id === id)
    if (rec) Object.assign(rec, patch)
  }),
  deleteHistory: vi.fn(async (id: string) => {
    store.history = store.history.filter((r) => r.id !== id)
  }),
  getPromptPresets: vi.fn(async () => []),
  getActivePresetId: vi.fn(async () => 'intent'),
  setActivePresetId: vi.fn(async () => { }),
}))
vi.mock('../../debugLog', () => ({
  addRuntimeEvent: vi.fn(),
  AI_LOG_SOURCE: 'ai',
  AI_EVENT_REQUEST: 'ai.request',
  AI_EVENT_OUTCOME: 'ai.outcome',
  AI_EVENT_ASK_REQUEST: 'ai.ask.request',
  AI_EVENT_ASK_OUTCOME: 'ai.ask.outcome',
}))
vi.mock('../../audioFileService', () => ({
  saveRecordingAudio: vi.fn(async (id: string) => `C:/audio/${id}.wav`),
}))
vi.mock('@tauri-apps/api/core', () => ({ invoke: vi.fn(async () => undefined) }))
vi.mock('../../textInsertion', () => ({
  captureActiveInsertionTarget: vi.fn(() => 'external'),
  clearCapturedInsertionTarget: vi.fn(),
  startInsertionTargetTracking: vi.fn(),
  stopInsertionTargetTracking: vi.fn(),
  insertTextIntoCapturedOrActiveElement: vi.fn(() => ({ ok: false })),
}))
vi.mock('../../personalization/store', async () => ({
  getAppPromptRules: vi.fn(async () => []),
  getUserStats: vi.fn(async () => (await import('../../personalization/defaults')).createDefaultUserStats()),
  recordSessionStats: vi.fn(async () => (await import('../../personalization/defaults')).createDefaultUserStats()),
}))
vi.mock('../../../stores/activePreset', () => ({ setActivePresetKnown: vi.fn() }))
vi.mock('@/i18n', () => ({ t: (key: string) => key, getLocale: () => 'zh-CN' }))

import * as bridge from '../../bridge'
import { invoke } from '@tauri-apps/api/core'
import { addRuntimeEvent } from '../../debugLog'
import { RecorderOrchestrator } from '../RecorderOrchestrator'

// ── 驱动工具 ──

function emit(name: string, payload?: unknown) {
  for (const cb of h.state.handlers[name] ?? []) cb(payload)
}

/** 让排队的 Promise 和 0ms 定时器都跑完。用真实定时器时会让出一次事件循环。 */
async function flush(times = 20) {
  for (let i = 0; i < times; i++) await Promise.resolve()
  if (!vi.isFakeTimers()) await new Promise((resolve) => setTimeout(resolve, 0))
  for (let i = 0; i < times; i++) await Promise.resolve()
}

/** 喂 n 秒 16 kHz 的音频帧（每帧 128 采样，与 AudioWorklet 一致）。 */
function feedAudio(seconds: number, amplitude = 3000) {
  const frames = Math.round((seconds * 16000) / 128)
  for (let i = 0; i < frames; i++) {
    const frame = new Int16Array(128)
    for (let s = 0; s < frame.length; s++) frame[s] = s % 2 === 0 ? amplitude : -amplitude
    h.state.data?.(frame.buffer.slice(0))
    h.state.pcm?.(frame)
  }
}

function overlayStates(): string[] {
  const calls = [
    ...vi.mocked(bridge.presentOverlay).mock.calls,
    ...vi.mocked(bridge.updateOverlay).mock.calls,
  ]
  return calls.map((c) => String((c[0] as { state?: string })?.state ?? ''))
}

function finalResult(text: string, extra: Record<string, unknown> = {}) {
  return {
    asrText: text,
    llmText: text,
    text,
    asrMs: 120,
    llmMs: 0,
    durationSec: 2,
    ...extra,
  }
}

let orch: RecorderOrchestrator

async function startedOrchestrator() {
  orch = new RecorderOrchestrator()
  await orch.init()
  await flush()
  return orch
}

/** 按下 → 喂音频 → 松开，停在 processing。 */
async function recordAndRelease(seconds = 2) {
  emit('ptt-down')
  await flush()
  if (orch.getState() !== 'recording') {
    const events = vi.mocked(addRuntimeEvent).mock.calls.map((c) => `${c[0]} ${c[1]} ${c[2]} ${JSON.stringify(c[3] ?? '').slice(0, 160)}`)
    throw new Error(`not recording; events:\n${events.slice(-15).join('\n')}`)
  }
  feedAudio(seconds)
  emit('ptt-up')
  await flush()
}

beforeEach(() => {
  for (const key of Object.keys(h.state.handlers)) delete h.state.handlers[key]
  store.history = []
  h.state.settings = {}
  h.state.probe = {
    editable: true, hwnd: '100', focusHwnd: '101', process: 'notepad.exe', probeId: 1, verdict: 'editable', detail: 'test',
  }
  h.state.pasteResult = { ok: true, strategy: 'clipboard' }
  provider.mode = 'local'
  provider.ready = true
  provider.stopAccepted = true
  provider.callbacks = null
  provider.connect.mockReset().mockImplementation(async (cbs: Record<string, (...args: unknown[]) => void>) => { provider.callbacks = cbs })
  provider.start.mockReset().mockImplementation(() => true)
  provider.stop.mockReset().mockImplementation(() => provider.stopAccepted)
  provider.cancel.mockReset()
  provider.sendAudio.mockReset()
  provider.disconnect.mockReset()
  provider.isReady.mockReset().mockImplementation(() => provider.ready)
  vi.mocked(bridge.pasteText).mockClear()
  vi.mocked(bridge.presentOverlay).mockClear()
  vi.mocked(bridge.updateOverlay).mockClear()
  vi.mocked(bridge.hideOverlay).mockClear()
  vi.mocked(bridge.deleteAudioFile).mockClear()
})

afterEach(() => {
  orch?.cleanup()
  vi.useRealTimers()
})

describe('RecorderOrchestrator 主路径', () => {
  it('正常一次：按住说话 → 识别 → 插字 → 无历史 → 回到空闲', async () => {
    await startedOrchestrator()
    await recordAndRelease(2)

    expect(orch.getState()).toBe('processing')
    expect(provider.start).toHaveBeenCalledTimes(1)
    expect(provider.stop).toHaveBeenCalledTimes(1)
    expect(provider.sendAudio).toHaveBeenCalled()

    provider.callbacks!.onFinal(finalResult('你好世界'))
    await flush(60)
    provider.callbacks!.onDone()
    await flush(60)

    expect(bridge.pasteText).toHaveBeenCalledTimes(1)
    expect(vi.mocked(bridge.pasteText).mock.calls[0][0]).toBe('你好世界')
    expect(store.history).toHaveLength(0)
    expect(orch.getState()).toBe('idle')
    expect(overlayStates()).toContain('listening')
    expect(overlayStates()).toContain('thinking')
  })
})

describe('RecorderOrchestrator 失败与边界路径', () => {
  it('按住不到 0.5 秒：取消会话，不存历史，不插字', async () => {
    await startedOrchestrator()
    await recordAndRelease(0.2)

    expect(provider.cancel).toHaveBeenCalled()
    expect(provider.stop).not.toHaveBeenCalled()
    expect(store.history).toHaveLength(0)
    expect(bridge.pasteText).not.toHaveBeenCalled()
    expect(orch.getState()).toBe('idle')
  })

  it('录音中按 Esc：取消，不存历史，不插字，提示「已取消」', async () => {
    await startedOrchestrator()
    emit('ptt-down')
    await flush()
    expect(orch.getState()).toBe('recording')
    feedAudio(1)
    emit('escape', { mode: 'cancel_recording', token: 1 })
    await flush(60)

    expect(provider.cancel).toHaveBeenCalled()
    expect(provider.stop).not.toHaveBeenCalled()
    expect(store.history).toHaveLength(0)
    expect(overlayStates()).toContain('toast')
    expect(orch.getState()).toBe('idle')

    // 取消之后的 PTT up 不应该再触发 stop
    emit('ptt-up')
    await flush()
    expect(provider.stop).not.toHaveBeenCalled()
  })

  it('免提：按一下开始、期间的按住说话事件被忽略、再按一下结束并正常出字', async () => {
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout', 'setInterval', 'clearInterval', 'Date'] })
    await startedOrchestrator()
    emit('hands-free')
    await flush()
    expect(orch.getState()).toBe('recording')

    feedAudio(2)
    // 免提期间的 PTT 松开不能把录音停掉
    emit('ptt-up')
    await flush()
    expect(orch.getState()).toBe('recording')

    await vi.advanceTimersByTimeAsync(600) // 过 500ms 冷却
    emit('hands-free')
    await flush()
    expect(orch.getState()).toBe('processing')
    expect(provider.stop).toHaveBeenCalledTimes(1)

    provider.callbacks!.onFinal(finalResult('免提一句'))
    await vi.advanceTimersByTimeAsync(50)
    await flush(60)
    expect(bridge.pasteText).toHaveBeenCalledTimes(1)
    expect(store.history).toHaveLength(0)
  })

})
