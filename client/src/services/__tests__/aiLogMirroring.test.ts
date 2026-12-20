import { beforeEach, describe, expect, it, vi } from 'vitest'

const mocks = vi.hoisted(() => ({ appendDebugLog: vi.fn() }))

// 只替换真正的落盘出口。debugLog 本体用真实实现 —— 这条测试要验的就是它里面那层
// 白名单过滤，mock 掉它等于什么都没验。
vi.mock('../bridge', () => ({ appendDebugLog: mocks.appendDebugLog }))

import {
  addRuntimeEvent,
  AI_EVENT_OUTCOME,
  AI_EVENT_REQUEST,
  AI_LOG_SOURCE,
  clearRuntimeEvents,
  getRuntimeEvents,
  SETTINGS_EVENT_MODEL_RENAMED,
} from '../debugLog'

interface MirroredPayload {
  kind?: string
  level?: string
  source?: string
  message?: string
  detail?: unknown
}

function mirrored(): MirroredPayload[] {
  return mocks.appendDebugLog.mock.calls.map((call) => call[0] as MirroredPayload)
}

function mirroredMessages(): string[] {
  return mirrored()
    .filter((p) => p.kind === 'runtime')
    .map((p) => p.message ?? '')
}

describe('隐私版不记录调试内容', () => {
  beforeEach(() => {
    mocks.appendDebugLog.mockClear()
    clearRuntimeEvents()
  })
  it.each([AI_EVENT_REQUEST,AI_EVENT_OUTCOME,SETTINGS_EVENT_MODEL_RENAMED,'ai.ask.request','ai.ask.outcome','mic','editor','speech','unknown'])('%s 无落盘或内存日志', (event)=>{
    for(const level of ['info','warn','error'] as const){
      addRuntimeEvent(level,AI_LOG_SOURCE,event,{text:'private',apiKey:'test'})
    }
    expect(mocks.appendDebugLog).not.toHaveBeenCalled()
    expect(getRuntimeEvents()).toEqual([])
  })
})
