import { invoke } from '@tauri-apps/api/core'
import type { ActiveMicrophoneInfo } from './audio'

// WebKit can defer getUserMedia until the hidden document is visible again.
// Use the system-authorized native device for menu bar / occluded dictation.
export function needsNativeCapture() {
  return typeof document !== 'undefined' && (document.hidden || !document.hasFocus())
}
let sequence = 0
type Session = { token:number; done:boolean; loop:Promise<void>; deliver:(b:ArrayBuffer)=>void }
let current:Session | undefined

export async function startBackgroundMic(
  preferred:string, onData:(b:ArrayBuffer)=>void, onFrame?: (pcm:Int16Array)=>void,
  onError?:()=>void,
):Promise<ActiveMicrophoneInfo> {
  if (current) throw new Error('上一次录音还未结束')
  const token = ++sequence
  await invoke('native_mic_start',{token,preferred})
  const s:Session = {token, done:false,loop:Promise.resolve(),deliver(b) {
    if (!b.byteLength) return
    onData(b)
    onFrame?.(new Int16Array(b))
  }}
  current = s
  s.loop = (async()=>{
    let empty = 0
    while (!s.done) {
      const chunk = await invoke<ArrayBuffer>('native_mic_pull',{token,finish:false})
      if (!chunk.byteLength && ++empty>100) throw new Error('麦克风没有返回音频')
      if (chunk.byteLength) empty=0
      s.deliver(chunk)
    }
  })().catch(()=>{
    if (!s.done) {
      void stopBackgroundMic().catch(()=>{})
      onError?.()
    }
  })
  return {deviceId:'',groupId:'',label:preferred,devices:[]}
}

export async function stopBackgroundMic() {
  const s = current
  if (!s) return
  s.done = true
  await s.loop
  if (current !== s) return
  current = undefined
  s.deliver(await invoke<ArrayBuffer>('native_mic_pull',{token:s.token,finish:true}))
}
