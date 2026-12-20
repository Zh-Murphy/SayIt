/// <reference lib="es2022.intl" />
import { computeAsrDiff } from '@/lib/asrDiff'
import type { HistoryRecord } from './store'

export interface Pair {
  from: string
  to: string
}
export const learningKey = 'localAsr.confirmedPhrases'

const ignored = new Set(
  '我想 打开 关闭 需要 一个 保存 使用 帮忙 启动 选择 进行 继续 新建 进入 开始 设置 请问 可以 有没有 把这个 我的 你的 他的 我说 这里 那里 现在 以后 今天 明天 你好 这个 那个 什么 现在 一下 然后 可以 就是 需要 一个 还是 有点 不要 不能 我们 你们 已经 没有 如果 时候 怎么 但是 所以 这样 那样 不用 一些 因为 帮我 直接 知道 还有 把它 问题 好像 觉得 自己 出来 再次 一起 是不是 为什么 怎么样 其实 把我 the and this that is to of it for you in on be an with'.split(
    ' ',
  ),
)
const protectedPart =
  /(?:https?:\/\/|www\.)[^\s，。！？]+|[\w.+-]+@[\w.-]+|(?:[a-z0-9-]+\.)+[a-z]{2,}(?:\/[^\s，。！？]*)?|[a-z0-9_-]{24,}|\d{5,}/gi
const usable = (s: string) =>
  typeof s === 'string' &&
  s.length >= 2 &&
  s.length <= 32 &&
  /^[\p{L}\p{M}\d][\p{L}\p{M}\d +#_-]*$/u.test(s) &&
  /\p{L}/u.test(s) &&
  !/\d{5,}|[a-zA-Z0-9_-]{24,}/.test(s) &&
  s === s.trim()
export function validPair(p: Pair) {
  return !!p && usable(p.from) && usable(p.to) && p.from !== p.to
}
export function readPairs(value: unknown): Pair[] {
  if (!Array.isArray(value)) return []
  return value.filter(validPair)
}

// Suggest compact edits only. Keep neighboring text on single-character changes
// so correcting one short phrase never implies replacing a character everywhere.
export function changes(before: string, after: string): Pair[] {
  if (!before || !after || before === after) return []
  if (Math.max(before.length, after.length) > 2000) {
    // Keep alignment across insertions in long recordings, refining each changed passage.
    const a = before.split(/(?<=[。！？!?\n])/u),
      b = after.split(/(?<=[。！？!?\n])/u)
    if (a.length > 1 && a.length === b.length) return a.flatMap((v, i) => changes(v, b[i]))
    let start = 0,
      end = 0,
      limit = Math.min(before.length, after.length)
    while (start < limit && before[start] === after[start]) start++
    while (end < limit - start && before[before.length - end - 1] === after[after.length - end - 1]) end++
    const l = Math.max(0, start - 8),
      r = Math.max(0, end - 8)
    if (l + r > 0) return changes(before.slice(l, before.length - r), after.slice(l, after.length - r))
    if (before.length !== after.length) return []
    const result: Pair[] = []
    for (let i = 0; i < before.length; i += 1500)
      result.push(...changes(before.slice(i, i + 1500), after.slice(i, i + 1500)))
    return result
  }
  const parts = computeAsrDiff(before, after)
  const result: Pair[] = []
  for (let i = 0; i < parts.length; ) {
    if (parts[i].kind === 'equal') {
      i++
      continue
    }
    const left = parts[i - 1]?.text ?? ''
    let from = '',
      to = ''
    while (i < parts.length && parts[i].kind !== 'equal') {
      const part = parts[i++]
      if (part.kind === 'delete') from += part.text
      else to += part.text
    }
    const right = parts[i]?.text ?? ''
    if (!from.trim() || !to.trim()) continue
    if (/^[A-Za-z0-9]+$/.test(from + to)) {
      const a = left.match(/[a-z0-9]+$/i)?.[0] ?? '',
        b = right.match(/^[a-z0-9]+/i)?.[0] ?? ''
      from = a + from + b
      to = a + to + b
    }
    if (Math.min(from.length, to.length) < 2) {
      const a = left.match(/\p{Script=Han}$/u)?.[0] ?? '',
        b = right.match(/^\p{Script=Han}/u)?.[0] ?? ''
      const suffix = a && /^[的了在是和把到有要吗给你我个用再]$/.test(b) ? '' : b
      const prefix = suffix && /^[的了在是和把到有要吗给你我个用再]$/.test(a) ? '' : a
      from = prefix + from + suffix
      to = prefix + to + suffix
    }
    const p = { from: from.trim(), to: to.trim() }
    if (validPair(p)) result.push(p)
  }
  return result
}

export type Entry = Pick<
  HistoryRecord,
  'asrText' | 'isEmpty' | 'asrCorrectedText' | 'manualEditedAt' | 'llmText'
>
export function createAnalysis() {
  const segmenter = new Intl.Segmenter('zh-CN', { granularity: 'word' })
  const counts = new Map<
    string,
    { word: string; count: number; records: number; last: number; quality: number }
  >()
  const edits = new Map<string, Pair & { count: number }>()
  let used = 0
  function feed(entries: Entry[], base = 0) {
    let order = base
    for (const e of entries) {
      const at = order++

      if (e.isEmpty || !e.asrText?.trim()) continue
      const corrected = e.asrCorrectedText || (e.manualEditedAt ? e.llmText : '')
      const text = (corrected || e.asrText).replace(protectedPart, ' ')
      used++
      const seen = new Set<string>()
      const add = (word: string, compound = false) => {
        const key = word.toLowerCase()
        if (ignored.has(key) || !usable(word)) return
        const w = counts.get(key) ?? { word, count: 0, records: 0, last: at, quality: 0 }
        w.last = Math.min(w.last, at)
        if (!compound || word.length <= 4) w.quality = 1
        if (corrected && corrected !== e.asrText && !e.asrText.includes(word)) w.quality = 2
        w.count++
        if (!seen.has(key)) w.records++
        counts.set(key, w)
        seen.add(key)
      }
      // ICU may split a name or a technical term like 麦克风 into 麦克 + 风.
      // Count adjacent fragments too, then suppress redundant shorter variants.
      const fragments: string[] = []
      for (const part of segmenter.segment(text)) {
        const word = part.segment
        if (
          !part.isWordLike ||
          !/^\p{Script=Han}+$/u.test(word) ||
          ignored.has(word) ||
          /^[帮想我的是你在了要和有吗就也不把给到让再能用啊呀去呢吧与来都又这那很个为它他她请说]$/u.test(word)
        ) {
          fragments.length = 0
          if (part.isWordLike) add(word)
          continue
        }
        fragments.push(word)
        if (fragments.length > 4) fragments.shift()
        add(word)
        let phrase = word
        for (let j = fragments.length - 2; j >= 0; j--) {
          phrase = fragments[j] + phrase
          if (phrase.length > 8) break
          add(phrase, true)
        }
      }
      if (!corrected) continue
      const once = new Set<string>()
      for (const pair of changes(
        e.asrText.replace(protectedPart, ' '),
        corrected.replace(protectedPart, ' '),
      )) {
        const key = JSON.stringify(pair)
        if (once.has(key)) continue
        once.add(key)
        edits.set(key, { ...pair, count: (edits.get(key)?.count ?? 0) + 1 })
      }
    }
  }
  function snapshot() {
    const score = (v: { records: number; last: number; quality: number }) =>
      (Math.log2(1 + v.records) + Math.max(0, 2 - Math.log10(1 + v.last))) *
      (v.quality === 2 ? 2 : v.quality === 1 ? 1 : 0.55)
    const ranked = [...counts.values()]
      .filter((w) => w.records >= 2)
      .sort((a, b) => score(b) - score(a) || b.count - a.count || b.word.length - a.word.length)
    const words: { word: string; count: number; records: number }[] = []
    const skip = new Set<string>()
    for (const { word, count, records } of ranked) {
      const key = records + '|' + count + '|'
      if (skip.has(key + word)) continue
      if (word.length <= 8 && /^\p{Script=Han}+$/u.test(word)) {
        for (let i = 0; i < word.length; i++)
          for (let j = i + 2; j <= word.length; j++) skip.add(key + word.slice(i, j))
      }
      words.push({ word, count, records })
    }
    return { used, words, suggestions: [...edits.values()].sort((a, b) => b.count - a.count) }
  }
  return { feed, snapshot }
}
export function analyze(entries: Entry[]) {
  const stats = createAnalysis()
  stats.feed(entries)
  return stats.snapshot()
}

// Match the longest confirmed phrase once, never reprocess a replacement.
export function applyPairs(text: string, value: unknown): string {
  const pairs = readPairs(value).filter((p) => text.includes(p.from))
  if (!pairs.length) return text
  const map = new Map(pairs.map((p) => [p.from, p.to]))
  const choices = [...map.keys()].sort((a, b) => b.length - a.length).map((x) => x.replace(/\+/g, '\\+'))
  const rx = new RegExp(choices.join('|'), 'gu')
  const correct = (s: string) =>
    s.replace(rx, (word: string, i: number) => {
      if (/^[a-z0-9]/i.test(word) && /[a-z0-9_]/i.test(s[i - 1] ?? '')) return word
      if (/[a-z0-9]$/i.test(word) && /[a-z0-9_]/i.test(s[i + word.length] ?? '')) return word
      return map.get(word) ?? word
    })
  let cursor = 0,
    result = ''
  for (const part of text.matchAll(protectedPart)) {
    result += correct(text.slice(cursor, part.index)) + part[0]
    cursor = part.index! + part[0].length
  }
  return result + correct(text.slice(cursor))
}
