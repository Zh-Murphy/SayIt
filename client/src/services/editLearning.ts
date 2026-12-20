import { useSyncExternalStore } from 'react'
import { listen } from '@tauri-apps/api/event'
import { getSetting, setSetting } from './store'
import { validPair, type Pair } from './personalWords'
import type { TextReplacementRule } from './textReplacement'

type Method = 'voice' | 'keyboard' | 'retype'
type Edit = Pair & { method: Method; run: string }
export type Evidence = Edit & { count: number; paused: boolean }
const key = 'localAsr.observedPairs'
type State = { enabled: boolean; rows: Evidence[]; failed: boolean }
let view: State = { enabled: false, rows: [], failed: false }
const subscribers = new Set<() => void>()
function publish(change: Partial<State>) {
  view = { ...view, ...change }
  subscribers.forEach((fn) => fn())
}
function subscribe(fn: () => void) {
  subscribers.add(fn)
  return () => {
    subscribers.delete(fn)
  }
}
export function useObserved() {
  return useSyncExternalStore(subscribe, () => view)
}
function safe(p: Edit) {
  return (
    !!p &&
    validPair(p) &&
    /^(voice|keyboard|retype)$/.test(p.method) &&
    /^\d+$/.test(p.run) &&
    [p.from, p.to].every(
      (s) =>
        /^[\p{L} ]{2,20}$/u.test(s) &&
        s.split(' ').length <= 3 &&
        !/^(?:这个|那个|我们|你们|他们|然后|不要|可以|没有|就是|是的|好的|the|and|yes|no)$/i.test(s),
    ) &&
    !p.to.includes(p.from) &&
    !p.from.includes(p.to)
  )
}
export function recordEdit(rows: Evidence[], e: Edit) {
  if (!safe(e) || rows.some((x) => x.from === e.from && x.run === e.run)) return rows
  const old = rows.find((x) => x.from === e.from && x.to === e.to)
  if (old?.paused) return rows
  return [
    { from: e.from, to: e.to, method: e.method, run: e.run, count: (old?.count ?? 0) + 1, paused: false },
    ...rows.filter((x) => x !== old),
  ]
}
export function eligible(rows: Evidence[], manual: Pair[] = [], excluded: string[] = []) {
  const blocked = new Set(excluded)
  const reserved = new Set(manual.flatMap((x) => [x.from, x.to]))
  const sources = new Set<string>(),
    ambiguous = new Set<string>()
  for (const r of rows) {
    if (r.paused) continue
    if (sources.has(r.from)) ambiguous.add(r.from)
    sources.add(r.from)
  }
  return rows.filter(
    (x) =>
      !x.paused &&
      !ambiguous.has(x.from) &&
      !blocked.has(x.to) &&
      !reserved.has(x.from) &&
      !reserved.has(x.to) &&
      !sources.has(x.to) &&
      !manual.some((p) => !!p.from && (x.from.includes(p.from) || x.to.includes(p.from))),
  )
}
export function activeCorrections(confirmed: Pair[], rules: TextReplacementRule[], excluded: string[] = []) {
  if (!view.enabled) return []
  return eligible(view.rows, [...confirmed, ...rules], excluded)
}
let sequence = Promise.resolve()
function enqueue(fn: () => Promise<void>) {
  sequence = sequence.then(fn).catch(() => publish({ failed: true }))
  return sequence
}
async function save(rows: Evidence[]) {
  if (rows === view.rows) return
  await setSetting(key, rows)
  publish({ rows, failed: false })
}
export function manageEdit(row: Evidence, action: 'pause' | 'remove') {
  return enqueue(() =>
    save(
      view.rows.flatMap((x) =>
        x.from !== row.from || x.to !== row.to ? [x] : action === 'remove' ? [] : [{ ...x, paused: !x.paused }],
      ),
    ),
  )
}
export function enableEdits(enabled: boolean) {
  return enqueue(async () => {
    await setSetting('localAsr.editLearning', enabled)
    publish({ enabled, failed: false })
  })
}
export function startEditLearning() {
  return enqueue(async () => {
    const rows = await getSetting<Evidence[]>(key, [])
    const enabled = await getSetting('localAsr.editLearning', true)
    publish({
      enabled,
      rows: Array.isArray(rows) ? rows.filter((x) => safe(x) && Number.isSafeInteger(x.count) && x.count > 0) : [],
    })
    await listen<Edit>('sayit-local-correction', ({ payload }) => {
      void enqueue(async () => {
        if (!view.enabled || !(await getSetting('historyEnabled', false))) return
        const prefs = await getSetting('localAsr.learningPrefs', { enabled: true })
        if (prefs.enabled !== false) await save(recordEdit(view.rows, payload))
      })
    })
  })
}
