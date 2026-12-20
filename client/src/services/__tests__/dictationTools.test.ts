import {expect,it} from 'vitest'
import {sceneFor,sceneWords,expandPhrase,defaults,renderPhrase} from '../dictationTools'
import {promptTerms} from '../learning'

it('distinguishes editors, chat and canvas without collecting a document',()=>{
 expect(sceneFor({bundleId:'com.tencent.xinWeChat'})).toBe('wechat')
 expect(sceneFor({processName:'Cursor'})).toBe('code')
 expect(sceneFor({bundleId:'com.openai.codex'})).toBe('chat')
 expect(sceneFor({bundleId:'com.openai.codex',sceneHint:'canvas'})).toBe('canvas')
 expect(sceneFor({processName:'Figma',sceneHint:'chat'})).toBe('chat')
 expect(sceneFor({processName:'Figma',isPassword:true})).toBeUndefined()
 expect(sceneFor({processName:'Figma'},'off')).toBeUndefined()
 expect(sceneFor({processName:'Other'},'code')).toBe('code')
 const words=sceneWords({processName:'Codex'},defaults)
 expect(promptTerms(['原词'],[],[],[],words)).toEqual(expect.arrayContaining(['Codex','原词']))
})
it('only expands a complete enabled phrase and escapes HTML',()=>{
 const entries=[{trigger:'客户跟进',body:'**您好**\n- [地址](https://example.org)',enabled:true}]
 const p=expandPhrase(' 客户 跟进。',entries)!
 expect(p.text).toBe('您好\n• 地址 (https://example.org)')
 expect(p.html).toContain('<strong>您好</strong>')
 expect(expandPhrase('今天做客户跟进',entries)).toBeUndefined()
 expect(expandPhrase('客户跟进',[{...entries[0],enabled:false}])).toBeUndefined()
 expect(renderPhrase('<img src="abc"> [bad](javascript:x) *safe*').html).not.toMatch(/<img|href=/)
})
