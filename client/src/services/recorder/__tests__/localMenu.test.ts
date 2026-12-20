import {it,expect,vi,afterEach} from 'vitest'
import {InsertionController} from '../InsertionController'
import {PasteService} from '../PasteService'
import {startBackgroundMic,stopBackgroundMic,needsNativeCapture} from '../../backgroundMic'
import {invoke} from '@tauri-apps/api/core'
vi.mock('@tauri-apps/api/core',()=>({invoke:vi.fn()}))
vi.mock('../../debugLog',()=>({addRuntimeEvent:vi.fn()}))
afterEach(()=>{ vi.unstubAllGlobals(); vi.clearAllMocks() })
const focus={hwnd:'93',recheckFocus:true,editable:true,process:'',detail:''}

it.each([
  ['first probe delayed', {...focus,editable:false},focus,1],
  ['secure',focus,{...focus,secure:true},0],
  ['switched apps',focus,{...focus,hwnd:'94'},0],
  ['lost focus',focus,{...focus,editable:false},0],
  ['normal',focus,focus,1],
  ['secret on start',{...focus,secure:true},focus,0],
] as const)('%s',async(_,first,last,n)=>{
  const paste=new PasteService()
  vi.spyOn(paste,'getProbeResult').mockResolvedValue({...last})
  vi.spyOn(paste,'pasteText').mockResolvedValue({ok:true,strategy:'cmd_v'})
  const status=await new InsertionController(paste).insert('test',{runId:1,probeResult:first,finalReceivedAt:0,
    protectClipboard:true,isCurrent:()=>true,waitForModifierRelease:async()=>{},beforeIrreversiblePaste:async()=>{}})
  expect(paste.pasteText).toHaveBeenCalledTimes(n)
  expect(status.kind).toBe(n?'inserted':'fallback')
})
it('hidden main window uses native audio, drains the pending chunk and tail once',async()=>{
  vi.stubGlobal('document',{hidden:true,hasFocus:()=>false})
  expect(needsNativeCapture()).toBe(true)
  const frames:number[]=[]
  const mock=vi.mocked(invoke)
  mock.mockResolvedValueOnce(undefined).mockImplementationOnce(async()=>new Promise(resolve=>setTimeout(()=>resolve(new Int16Array([11]).buffer),5)))
    .mockResolvedValueOnce(new Int16Array([22]).buffer)
  await startBackgroundMic('',b=>frames.push(new Int16Array(b)[0]))
  await stopBackgroundMic()
  await stopBackgroundMic()
  expect(frames).toEqual([11,22])
  expect(mock.mock.calls.map(x=>x[0])).toEqual(['native_mic_start','native_mic_pull','native_mic_pull'])
  expect(mock.mock.calls[2]?.[1]).toMatchObject({finish:true})
})
it('no audio if native authorization fails',async()=>{
  vi.mocked(invoke).mockRejectedValueOnce(Error('denied'))
  await expect(startBackgroundMic('',()=>{})).rejects.toThrow('denied')
  await stopBackgroundMic()
  expect(invoke).toHaveBeenCalledTimes(1)
})

it('sends one native paste to a pinned window even without caret or text control',async()=>{
  const paste=new PasteService()
  const target={...focus,recheckFocus:false,hasCaret:false,stopToken:55,gate:'no_signal'}
  vi.spyOn(paste,'getProbeResult').mockResolvedValue({...focus,editable:false})
  vi.spyOn(paste,'pasteText').mockResolvedValue({ok:true,strategy:'cmd_v'})
  const status=await new InsertionController(paste).insert('test',{runId:1,probeResult:target,finalReceivedAt:0,
    protectClipboard:true,isCurrent:()=>true,waitForModifierRelease:async()=>{},beforeIrreversiblePaste:async()=>{}})
  expect(paste.getProbeResult).not.toHaveBeenCalled()
  expect(paste.pasteText).toHaveBeenCalledTimes(1)
  expect(paste.pasteText).toHaveBeenCalledWith('test',target,true)
  expect(status.kind).toBe('inserted')
})
