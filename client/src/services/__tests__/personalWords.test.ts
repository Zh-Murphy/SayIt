import { describe, expect, it, vi } from 'vitest'
import { analyze, changes, applyPairs, validPair, learningKey } from '../personalWords'
import { applyTextTransforms } from '../textPostProcess'
const rule = { from: '点差', to: '点叉' }
const store = vi.hoisted(() => ({ getSetting: vi.fn(async (_key: string, fallback: any) => fallback) }))
vi.mock('../store', () => store)
function entry(asrText: string, llmText = asrText) {
  return { asrText, llmText }
}
describe('personal dictation', () => {
  it('counts terms across records without inflating their document count', () => {
    const { words } = analyze([entry('麦克风，麦克风。测试测试。'), entry('麦克风。')])
    expect(words).toContainEqual({ word: '麦克风', records: 2, count: 3 })
    expect(words.every((w) => w.records > 1)).toBe(true)
  })
  it('ignores automatic edits and skipped entries', () => {
    expect(
      analyze([entry('检查', '点叉'), { ...entry('检查'), isEmpty: true, asrCorrectedText: '点叉' }]),
    ).toEqual({ used: 1, words: [], suggestions: [] })
  })
  it('counts corrections, including local text-only history and manual edits', () => {
    const a = entry('点击检查以后', '点击点叉以后')
    expect(
      analyze([
        { ...a, manualEditedAt: 1 },
        { ...a, asrCorrectedText: a.llmText },
      ]).suggestions,
    ).toContainEqual({ from: '检查', to: '点叉', count: 2 })
  })
  it('adds context for single characters', () => {
    expect(changes('点差', '点叉')).toEqual([rule])
    expect(changes('慢', '卖')).toEqual([])
  })
  it('handles short English spelling fixes', () => {
    expect(changes('使用 Codax。', '使用 Codex。')).toEqual([{ from: 'Codax', to: 'Codex' }])
  })
  it('will not turn numbers, links or email addresses into frequent words', () => {
    const a = entry('foo@example.com https://foo.test/secret 1234567890')
    expect(analyze([a, a]).words).toEqual([])
  })
  it('scans beyond 500 entries and ignores malformed rules', () => {
    expect(analyze(Array.from({ length: 540 }, () => entry('麦克风'))).used).toBe(540)
    expect(applyPairs('点差', [null, {}, rule])).toBe('点叉')
    expect(validPair({ from: '慢', to: '最好' })).toBe(false)
    expect(validPair({ from: '123456', to: '其他' })).toBe(false)
  })
  it('does not cascade, uses longest match first and respects English word boundaries', () => {
    const rules = [
      rule,
      { from: '点叉', to: '错误' },
      { from: '点差后', to: '关窗后' },
      { from: 'CAD', to: '图纸' },
    ]
    expect(applyPairs('点差，点差后 CAD CADence xCAD', rules)).toBe('点叉，关窗后 图纸 CADence xCAD')
    expect(applyPairs('https://CAD.org/pdf CAD@domain.cn', rules)).toBe('https://CAD.org/pdf CAD@domain.cn')
    expect(applyPairs('C++', [{ from: 'C++', to: 'C语言' }])).toBe('C语言')
  })
  it('uses confirmed rules on new raw dictation only, stops on removal', async () => {
    store.getSetting.mockImplementation(async (key, fallback) => (key === learningKey ? [rule] : fallback))
    expect(await applyTextTransforms('点差')).toBe('点叉')
    expect(await applyTextTransforms('点差', { rawAsr: false })).toBe('点差')
    store.getSetting.mockImplementation(async (_, fallback) => fallback)
    expect(await applyTextTransforms('点差')).toBe('点差')
  })
})
