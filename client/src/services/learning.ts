import { activeCorrections } from './editLearning'
import { invoke } from '@tauri-apps/api/core'
import { useSyncExternalStore } from 'react'
import { createAnalysis, learningKey, readPairs, type Entry, type Pair } from './personalWords'
import { getSetting, setSetting } from './store'
import type { TextReplacementRule } from './textReplacement'

type State = ReturnType<ReturnType<typeof createAnalysis>['snapshot']> & {
  imported: number
  busy: boolean
  failed: boolean
  excluded: string[]
  enabled: boolean
}
let stats = createAnalysis()
let state: State = { ...stats.snapshot(), imported: 0, busy: false, failed: false, excluded: [], enabled: true }
let version = 0,
  order = 0,
  initialized = false
const listeners = new Set<() => void>()
function publish(delta: Partial<State>) {
  state = { ...state, ...delta }
  listeners.forEach((fn) => fn())
}
function subscribe(fn: () => void) {
  listeners.add(fn)
  return () => {
    listeners.delete(fn)
  }
}
export const useLearning = () => useSyncExternalStore(subscribe, () => state)
const tick = () => new Promise<void>((resolve) => setTimeout(resolve, 0))
type Row = Entry & { cursor: number }
const prefs = 'localAsr.learningPrefs'
export async function preferences(delta: Partial<Pick<State, 'enabled' | 'excluded'>>) {
  const next = { enabled: state.enabled, excluded: state.excluded, ...delta }
  await setSetting(prefs, next)
  publish(next)
}
export async function rebuild() {
  const id = ++version
  publish({ busy: true, failed: false })
  try {
    const cfg = await getSetting(prefs, { enabled: true, excluded: [] as string[] })
    const next = createAnalysis()
    let imported = 0
    for (const source of [false, true]) {
      let cursor: number | null = null,
        n = 0
      while (id === version) {
        const rows: Row[] = await invoke('learning_page', { imported: source, cursor })
        if (id !== version) return
        for (let i = 0; i < rows.length; i += 20) {
          if (id !== version) return
          next.feed(rows.slice(i, i + 20), n + i)
          if (i + 20 < rows.length) await tick()
        }
        n += rows.length
        if (rows.length < 100) break
        const last: number = rows[rows.length - 1].cursor
        if (last === cursor) throw Error('cursor')
        cursor = last
        await tick()
      }
      if (source) imported = n
    }
    if (id !== version) return
    stats = next
    order = 0
    initialized = true
    publish({
      ...stats.snapshot(),
      imported,
      busy: false,
      enabled: cfg.enabled !== false,
      excluded: Array.isArray(cfg.excluded) ? cfg.excluded : [],
    })
  } catch {
    if (id === version) {
      initialized = false
      stats = createAnalysis()
      publish({ ...stats.snapshot(), busy: false, failed: true })
    }
  }
}
export function startLearning() {
  if (typeof window === 'undefined') return
  window.addEventListener('sayit-history-change', (event) => {
    const row = (event as CustomEvent<Entry | undefined>).detail
    if (!row || !initialized || state.busy) {
      void rebuild()
      return
    }
    // Let the paste finish before incrementally adding this entry.
    const id = version
    setTimeout(() => {
      if (id !== version) return
      stats.feed([row], --order)
      publish(stats.snapshot())
    }, 0)
  })
  void rebuild()
}
export function learnedTerms(){
  if(!state.enabled)return []
  const excluded=new Set(state.excluded)
  return state.words.map(x=>x.word).filter(x=>!excluded.has(x))
}
export function learningStatus() {
  return { enabled: state.enabled, excluded: state.excluded }
}
export type Sample = { original: string; corrected: string; occurrence: number }
export async function importExamples(rows: Sample[], progress: (n: number) => void) {
  let added = 0
  try {
    for (let i = 0; i < rows.length; i += 200) {
      added += await invoke<number>('learning_import', { rows: rows.slice(i, i + 200) })
      progress(Math.min(rows.length, i + 200))
    }
    return added
  } finally {
    await rebuild()
  }
}
export async function clearImports() {
  await invoke('learning_clear_imports')
  await rebuild()
}
// Distinct banks. Only the per-utterance context is bounded, never the corpus.
// Explicit fixes override bad spellings learned from uncorrected history.
export function promptTerms(manual: string[], learned: string[], confirmed: Pair[], rules: TextReplacementRule[],scene:string[]=[]) {
  const edits = rules.filter(
    (r) => r?.enabled && typeof r.from === 'string' && typeof r.to === 'string' && !r.id?.startsWith('builtin_'),
  )
  const wrong = new Set([...edits, ...confirmed].map((p) => p.from.trim().toLowerCase()))
  const banks = [confirmed.map((p) => p.to), scene, manual, edits.map((p) => p.to), learned]
  const out: string[] = [],
    seen = new Set<string>()
  let bytes = 0
  const encoder = new TextEncoder()
  for (let i = 0; i < Math.max(...banks.map((b) => b.length)); i++) {
    for (const bank of banks) {
      const term = bank[i]?.trim()
      if (
        !term ||
        term.length > 32 ||
        !/^[\p{L}\p{M}\d ._+#-]+$/u.test(term) ||
        !/\p{L}/u.test(term) ||
        /\d{5,}|[a-z0-9_-]{24,}/i.test(term)
      )
        continue
      const k = term.toLowerCase()
      if (seen.has(k) || wrong.has(k)) continue
      const len = encoder.encode(term).length
      if (bytes + len > 240) continue
      seen.add(k)
      bytes += len
      out.push(term)
      if (out.length >= 24 || bytes === 240) return out
    }
  }
  return out
}
export async function recognitionWords(manual: string[] = [],scene:string[]=[]) {
  try {
    const [pairs, rules, mobile] = await Promise.all([
      getSetting(learningKey, []),
      getSetting<TextReplacementRule[]>('textReplacements', []),
      getSetting<string[]>('iphone.personal', []),
    ])
    const excluded = new Set(state.excluded)
    const extra = state.enabled ? state.words.filter((w) => !excluded.has(w.word)).map((w) => w.word) : []
    const confirmed = readPairs(pairs)
    const edits = state.enabled ? activeCorrections(confirmed, rules, state.excluded) : []
    return promptTerms([...(Array.isArray(mobile)?mobile:[]), ...manual], extra, [...confirmed, ...edits], rules,scene.filter(w=>!excluded.has(w)))
  } catch {
    return promptTerms(manual, [], [], [],scene)
  }
}
