import { describe, it, vi, expect } from 'vitest'
import { recordEdit, eligible, startEditLearning, activeCorrections, enableEdits, manageEdit } from '../editLearning'
import { applyTextTransforms } from '../textPostProcess'
import { recognitionWords, preferences } from '../learning'
const stub = vi.hoisted(() => ({ data: new Map<string, unknown>([['historyEnabled', true]]), dispatch: vi.fn() }))
vi.mock('../store', () => ({
  getSetting: async (k: string, v: unknown) => stub.data.get(k) ?? v,
  setSetting: async (k: string, v: unknown) => {
    stub.data.set(k, v)
  },
}))
vi.mock('@tauri-apps/api/event', () => ({
  listen: async (_: string, cb: Function) => {
    stub.dispatch.mockImplementation((payload) => cb({ payload }))
  },
}))
const edit = { from: '序语', to: '序屿', method: 'voice' as const, run: '100' }
describe('local editor feedback', () => {
  it('only counts a specific correction once for one original utterance', () => {
    const first = recordEdit([], edit)
    expect(recordEdit(first, edit)).toBe(first)
    expect(recordEdit(first, { ...edit, method: 'retype', run: '101' })[0].count).toBe(2)
    expect(eligible(first, [{ from: '序语', to: '别的' }])).toHaveLength(0)
    expect(eligible(first, [], ['序屿'])).toHaveLength(0)
  })
  it('rejects private fragments, changes of intent, one-character and common substitutions', () => {
    for (const to of [
      'test@example.com',
      'https://example.org',
      '123456',
      '就是',
      '序',
      'a b c d',
      '序语又说',
      'token_key',
    ]) {
      expect(recordEdit([], { ...edit, to })).toHaveLength(0)
    }
  })
  it('enables hints first, then replacement, stops on conflict and permits recovery', async () => {
    await startEditLearning()
    const send = async (run: string, method: string, to = edit.to) => {
      stub.dispatch({ ...edit, run, method, to })
      await new Promise((resolve) => setTimeout(resolve, 0))
    }
    await send('1', 'keyboard')
    expect(await recognitionWords()).toContain('序屿')
    await send('2', 'retype')
    expect(await applyTextTransforms('打开序语')).toBe('打开序语')
    await send('3', 'voice')
    const row = activeCorrections([], [])[0]
    expect(row.count).toBe(3)
    expect(await applyTextTransforms('打开序语')).toBe('打开序屿')
    expect(await applyTextTransforms('打开序语', { rawAsr: false })).toBe('打开序语')
    await preferences({ excluded: ['序屿'] })
    expect(await applyTextTransforms('打开序语')).toBe('打开序语')
    await preferences({ excluded: [] })
    await enableEdits(false)
    expect(await applyTextTransforms('打开序语')).toBe('打开序语')
    await enableEdits(true)
    stub.data.set('textReplacements', [{ id: 'mine', from: '序语', to: '自选', enabled: true }])
    expect(await applyTextTransforms('打开序语')).toBe('打开自选')
    stub.data.delete('textReplacements')
    await send('4', 'voice', '旭宇')
    expect(activeCorrections([], [])).toHaveLength(0)
    await manageEdit(row, 'remove')
    expect(activeCorrections([], [])[0].to).toBe('旭宇')
    stub.data.set('historyEnabled', false)
    await send('5', 'voice')
    expect(activeCorrections([], [])).toHaveLength(1)
  })
})
