export interface DebugMessage {
  time: number
  direction: 'sent' | 'received'
  type: string
  data: unknown
}

export interface DebugSession {
  id: string
  startTime: number
  endTime?: number
  systemPrompt?: string
  sampleRate?: number
  messages: DebugMessage[]
  audioChunks: ArrayBuffer[]  // raw PCM Int16 buffers sent to backend
}

export interface RuntimeEvent {
  time: number
  level: 'info' | 'warn' | 'error'
  source: string
  message: string
  detail?: unknown
}

export const AI_LOG_SOURCE = 'ai'
export const SERVER_AI_LOG_SOURCE = 'server_ai'
export const AI_EVENT_REQUEST = 'ai.request'
export const AI_EVENT_OUTCOME = 'ai.outcome'
export const AI_EVENT_ASK_REQUEST = 'ai.ask.request'
export const AI_EVENT_ASK_OUTCOME = 'ai.ask.outcome'
export const SETTINGS_EVENT_MODEL_RENAMED = 'settings.retired_model_renamed'
export function addRuntimeEvent(level: RuntimeEvent['level'], source: string, message: string, detail?: unknown) {}
export function startSession(opts?: {systemPrompt?:string}) {}
export function endSession() {}
export function hasActiveSession(){return false}
export function addMsg(direction: string,type: string,data: unknown) {}
export function addAudioChunk(buffer:ArrayBuffer) {}
export function getSessions(): DebugSession[]{return []}
export function clearSessions(){}
export function getRuntimeEvents(): RuntimeEvent[]{return []}
export function clearRuntimeEvents(){}
export function getSessionAudioBlob(session:DebugSession): Blob|null{return null}
