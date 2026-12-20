import { it, expect, vi, describe } from 'vitest'
import { parseFile, examples } from '../corpus'
import { analyze, createAnalysis, changes, applyPairs, readPairs } from '../personalWords'
import { promptTerms, rebuild, preferences, recognitionWords } from '../learning'
const stub = vi.hoisted(() => ({
  invoke: vi.fn(),
  get: vi.fn(async (_: string, v: unknown) => v),
  set: vi.fn(),
}))
vi.mock('@tauri-apps/api/core', () => ({ invoke: stub.invoke }))
vi.mock('../store', () => ({ getSetting: stub.get, setSetting: stub.set }))
describe('corpus import and hotword integration', () => {
  it('loads corpus text without truncating records or long content', () => {
    const s = createAnalysis()
    for (let i = 0; i < 12; i++)
      s.feed(
        Array.from({ length: 100 }, () => ({ asrText: '我想打开序屿。', llmText: '' })),
        i * 100,
      )
    expect(s.snapshot().used).toBe(1200)
    expect(s.snapshot().words.find((w) => w.word === '序屿')?.records).toBe(1200)
    const long = { asrText: '。'.repeat(4400) + '麦克风', llmText: '' }
    expect(analyze([long, long]).words[0].word).toBe('麦克风')
    expect(changes(long.asrText + '序语', long.asrText + '序屿').length).toBeGreaterThan(0)
  })
  it('unlimited rule storage and single-pass correction', () => {
    const pairs = Array.from({ length: 410 }, (_, i) => ({ from: '识别' + i, to: '更正' + i }))
    expect(readPairs(pairs).length).toBe(410)
    expect(applyPairs('识别409', pairs)).toBe('更正409')
  })
  it('preserves CSV quoting, multiline values, headers and field remapping', () => {
    const table = parseFile('any.csv', '\uFEFFsource,new\r\n"a,""b""","c\nd"\n')
    expect(examples({ ...table, target: 'new' })).toEqual([
      { original: 'a,"b"', corrected: 'c\nd', occurrence: 1 },
    ])
    expect(() => parseFile('x.csv', 'a,b\n"hello')).toThrow()
  })
  it('imports JSON, JSONL, TSV, TXT, and timed subtitles', () => {
    expect(
      examples(parseFile('a.json', '{"data":[{"asrText":"原文","asrCorrectedText":"改文"}]}'))[0].corrected,
    ).toBe('改文')
    expect(examples(parseFile('a.jsonl', '{"foo":"word"}\n{"foo":"word"}'))[1].occurrence).toBe(2)
    expect(examples(parseFile('a.tsv', '原文\t纠正\n点差\t点叉'))[0].corrected).toBe('点叉')
    expect(examples(parseFile('a.txt', 'a\nb\n\n')).length).toBe(2)
    expect(examples(parseFile('a.srt', '1\n00:00:01,000 --> 00:00:03,000\n打开麦克风\n'))[0].original).toBe(
      '打开麦克风',
    )
  })
  it('balances manual, automatic, replacement and confirmed words without teaching wrong forms', () => {
    const result = promptTerms(
      ['麦克风', '序语', '12345678'],
      ['灵动岛', '麦克风', '点差', '<|im_end|>'],
      [{ from: '序语', to: '序屿' }],
      [{ from: '点差', to: '点叉', enabled: true, id: 'custom' }],
    )
    expect(result).toEqual(['序屿', '麦克风', '点叉', '灵动岛'])
  })
  it('reads every page, then feeds repeated words into speech recognition and honors exclusion', async () => {
    stub.invoke.mockImplementation(async (_cmd, query) => {
      if (query.imported) return [{ cursor: 1, asrText: '序屿。' }]
      const start = query.cursor ?? 0
      return Array.from({ length: Math.min(100, 701 - start) }, (_, i) => ({
        cursor: start + i + 1,
        asrText: start + i === 700 ? '序屿。' : '你好。',
      }))
    })
    await rebuild()
    expect(stub.invoke).toHaveBeenCalledTimes(9)
    expect(await recognitionWords()).toContain('序屿')
    await preferences({ excluded: ['序屿'] })
    expect(await recognitionWords()).not.toContain('序屿')
    await preferences({ enabled: false })
    expect(await recognitionWords(['手动词'])).toEqual(['手动词'])
  })
})
