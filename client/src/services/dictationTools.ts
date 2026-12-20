import type { ActiveAppContext } from '@/types/appContext'

export const scenes = {
  wechat: { name: '微信', terms: '微信 朋友圈 公众号 小程序 企业微信', style: '保持微信口语和原本的人称。' },
  code: { name: '编程', terms: 'GitHub TypeScript Rust API Swift Python', style: '保留代码标识符的大小写与符号。' },
  chat: { name: 'AI 对话', terms: 'Codex ChatGPT Claude 提示词 上下文', style: '保留提问和指令，不回答问题。' },
  canvas: { name: '画布', terms: '画布 图层 节点 连线 画板 蒙版', style: '保留画布、图层和节点的名称。' },
}
export type Scene = keyof typeof scenes
export interface ScenePrefs {
  mode: Scene | 'auto' | 'off'
  terms: Partial<Record<Scene, string>>
}
export interface Phrase {
  trigger: string
  body: string
  enabled: boolean
}
export const defaults: ScenePrefs = { mode: 'auto', terms: {} }
export function sceneFor(ctx: ActiveAppContext | null, mode: ScenePrefs['mode'] = 'auto'): Scene | undefined {
  if (!ctx || ctx.isPassword || mode === 'off') return
  if (mode !== 'auto') return Object.prototype.hasOwnProperty.call(scenes, mode) ? mode : undefined
  const label = [ctx.bundleId, ctx.processName].join(' ').toLowerCase()
  if (ctx.sceneHint === 'canvas' || ctx.sceneHint === 'code') return ctx.sceneHint
  if (/wechat|weixin|微信/.test(label)) return 'wechat'
  if (ctx.sceneHint === 'chat' || /codex|chatgpt|claude|deepseek/.test(label)) return 'chat'
  if (
    /vscode|visual studio code|cursor|xcode|jetbrains|sublime text|\bzed\b|android studio|code - insiders/.test(label)
  )
    return 'code'
  if (/figma|xuyu|序屿|\borca\b|sketch|excalidraw/.test(label)) return 'canvas'
}
export function sceneWords(ctx: ActiveAppContext | null, prefs: ScenePrefs) {
  const scene = sceneFor(ctx, prefs.mode)
  if (!scene) return []
  const terms = (prefs.terms?.[scene] ?? scenes[scene].terms).split(/[\s，,、]+/).filter(Boolean)
  return [...new Set(terms)].slice(0, 8)
}
export function phraseKey(s: string) {
  return s
    .normalize('NFKC')
    .toLowerCase()
    .replace(/\s+/gu, '')
    .replace(/^[，。,.!?:;！？、…]+|[，。,.!?:;！？、…]+$/gu, '')
}
export function validPhrases(value: unknown): Phrase[] {
  return Array.isArray(value)
    ? value.filter(
        (p) =>
          typeof p?.trigger === 'string' &&
          phraseKey(p.trigger) &&
          typeof p.body === 'string' &&
          p.body.trim() &&
          typeof p.enabled === 'boolean',
      )
    : []
}
function escape(s: string) {
  return s
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;')
}
export function renderPhrase(body: string) {
  let rich = false
  const line = (input: string, html: boolean) => {
    const list = /^[-*] /.test(input)
    if (list) {
      rich = true
      input = input.slice(2)
    }
    let out = list ? '• ' : '',
      start = 0
    for (const m of input.matchAll(/\*\*([^*\n]+)\*\*|\*([^*\n]+)\*|\[([^\]\n]+)\]\((https?:\/\/[^\s<>"'()]+)\)/gu)) {
      rich = true
      const prefix = input.slice(start, m.index)
      const value = m[1] || m[2] || m[3]
      const tag = m[1] ? 'strong' : 'em'
      out += html
        ? escape(prefix) +
          (m[4]
            ? '<a href="' + escape(m[4]) + '">' + escape(value) + '</a>'
            : '<' + tag + '>' + escape(value) + '</' + tag + '>')
        : prefix + value + (m[4] ? ' (' + m[4] + ')' : '')
      start = m.index! + m[0].length
    }
    return out + (html ? escape(input.slice(start)) : input.slice(start))
  }
  const lines = body.replace(/\r\n?/g, '\n').split('\n')
  const text = lines.map((v) => line(v, false)).join('\n')
  return {
    text,
    html: rich ? '<meta charset="utf-8"><div>' + lines.map((v) => line(v, true)).join('<br>') + '</div>' : undefined,
  }
}
export function expandPhrase(spoken: string, phrases: Phrase[]) {
  const key = phraseKey(spoken)
  const phrase = key && phrases.find((p) => p.enabled && phraseKey(p.trigger) === key)
  return phrase ? renderPhrase(phrase.body) : undefined
}
