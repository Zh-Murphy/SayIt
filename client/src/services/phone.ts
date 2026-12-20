import { invoke } from '@tauri-apps/api/core'
import { listen } from '@tauri-apps/api/event'
import { getSetting } from './store'
import { validPhrases, renderPhrase, expandPhrase } from './dictationTools'
import { applyTextTransforms } from './textPostProcess'
import { getTextReplacements } from './textReplacement'
import { activeCorrections } from './editLearning'
import { learningKey, readPairs } from './personalWords'
import { learningStatus, learnedTerms, recognitionWords } from './learning'
import * as hot from './hotwords/model'

export interface LinkStatus {
  ready: boolean
  enabled: boolean
  last: number
  qr?: string
}
export const phoneStatus = (action = 'status') => invoke<LinkStatus>('phone_status', { action })

async function makeSnapshot() {
  const [base, extras, active, themes, themeState, rules, confirmed, phrases] = await Promise.all([
    getSetting(hot.BUILTIN_SET_WORDS_KEY, {}),
    getSetting(hot.BUILTIN_SET_EXTRA_WORDS_KEY, {}),
    getSetting(hot.BUILTIN_SET_ACTIVE_KEY, {}),
    getSetting(hot.CUSTOM_THEMES_KEY, []),
    getSetting(hot.CUSTOM_THEME_ACTIVE_KEY, {}),
    getTextReplacements(),
    getSetting(learningKey, []),
    getSetting('localPhrases', []),
  ])
  const groups = hot.normalizeCustomThemes(themes)
  const manual = hot.collectActiveSourceWords(
    hot.normalizeBuiltinSetWords(base, extras),
    hot.normalizeBuiltinSetActive(active),
    groups,
    hot.normalizeCustomThemeActive(themeState, groups),
  )
  const prefs = learningStatus(),
    edits = readPairs(confirmed)
  const learned = prefs.enabled ? activeCorrections(edits, rules, prefs.excluded).filter((p) => p.count >= 3) : []
  return {
    words: [...new Set([...manual, ...learnedTerms()])],
    prompt: await recognitionWords(manual),
    rules: [...edits, ...learned, ...rules.filter((r) => r.enabled)].map(({ from, to }) => ({ from, to })),
    phrases: validPhrases(phrases)
      .filter((p) => p.enabled)
      .map((p) => ({ from: p.trigger, to: renderPhrase(p.body).text })),
  }
}
let previous = '',
  refreshing = false
export async function publishPhoneRules() {
  if (refreshing) return
  refreshing = true
  try {
    if (!(await phoneStatus()).enabled) {
      previous = ''
      return
    }
    const snapshot = await makeSnapshot()
    const signature = JSON.stringify(snapshot)
    if (signature !== previous) {
      await invoke('phone_rules', { snapshot })
      previous = signature
    }
  } finally {
    refreshing = false
  }
}

export async function startPhone() {
  await listen('phone-refresh', () => window.dispatchEvent(new CustomEvent('sayit-history-change')))
  await listen<{ id: string; raw: string }>('phone-format', async ({ payload }) => {
    const { id, raw } = payload
    try {
      const phrase = expandPhrase(raw, validPhrases(await getSetting('localPhrases', [])))
      const text = phrase?.text ?? (await applyTextTransforms(raw))
      await invoke('phone_formatted', { id, text })
    } catch {
      await invoke('phone_formatted', { id, text: '' }).catch(() => {})
    }
  })
  const tick = () => {
    void publishPhoneRules().catch(() => {})
  }
  tick()
  window.setInterval(tick, 10000)
}
