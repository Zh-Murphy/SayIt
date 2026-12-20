// Exercise the bundled capture bridge without opening any audio device or URL.
const fs = require("node:fs"), vm = require("node:vm"), assert = require("node:assert/strict")
const source = fs.readFileSync("Keyboard/KeyAudio.swift","utf8").split("<script>")[1].split("</script>")[0]
;(async () => {
 for (const rate of [44100,48000,16000]) {
  const messages=[]
  let stops=0, opens=0, clock=0, watch
  const node={connect(){},disconnect(){}}
  const track={stop(){stops++}}
  const context=vm.createContext({
   btoa, performance:{now:()=>clock},setInterval:f=>(watch=f),clearInterval:()=>{watch=null},
   window:{addEventListener(){},webkit:{messageHandlers:{voice:{postMessage:m=>messages.push(m)}}}},
   navigator:{audioSession:{set type(_){throw Error("unsupported")}},mediaDevices:{getUserMedia:async()=>{opens++;return {getTracks:()=>[track],getAudioTracks:()=>[track]}}}},
   AudioContext:class {
    sampleRate=rate
    createMediaStreamSource(){return {connect(){},disconnect(){}}}
    createScriptProcessor(){return node}
    async resume(){}
    async close(){}
   }
  })
  await vm.runInContext(source,context)
  assert.deepEqual(messages.splice(0),['ready'])
  assert.equal(opens,0)
  await vm.runInContext('startCapture()',context)
  await vm.runInContext('startCapture()',context)
  assert.equal(opens,1)
  for(let i=0;i<32;i++) node.onaudioprocess({inputBuffer:{getChannelData:()=>new Float32Array(2048).fill(.5)}})
  const pcm=Buffer.concat(messages.map(m=>Buffer.from(m,"base64")))
  assert.ok(Math.abs(pcm.length/2-2048*32*16000/rate)<=1.01)
  assert.equal(pcm.readInt16LE(0),16384)
  if(rate===16000){clock=3100;watch()}
  vm.runInContext('finish();finish()',context)
  assert.equal(watch,null)
  assert.equal(stops,1)
  assert.equal(messages.at(-1),rate===16000?'interrupted':'closed')
  console.log('PASS',rate,'Hz to signed 16 kHz, release once')
 }
 for(const mode of ['denied','unavailable','cancel']){
   const events=[]
   let release,stops=0
   const context=vm.createContext({performance:{now:()=>0},setInterval(){},clearInterval(){},
     window:{addEventListener(){},webkit:{messageHandlers:{voice:{postMessage:m=>events.push(m)}}}},
     navigator:mode==='unavailable'?{}:{mediaDevices:{getUserMedia:async()=>{
       if(mode==='denied')throw {name:'NotAllowedError'}
       return new Promise(r=>release=r)
     }}}})
   vm.runInContext(source,context)
   const started=vm.runInContext('startCapture()',context)
   if(mode==='cancel'){
     vm.runInContext('finish()',context)
     release({getTracks:()=>[{stop:()=>stops++}]})
   }
   await started
   assert.deepEqual(events,['ready',mode==='cancel'?'closed':mode])
   assert.equal(stops,mode==='cancel'?1:0)
   console.log('PASS',mode)
 }
})().catch(e=>{console.error(e);process.exitCode=1})
