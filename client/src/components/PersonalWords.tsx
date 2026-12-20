import { ObservedEdits } from './ObservedEdits'
import { useEffect, useRef, useState } from 'react'
import { ArrowRight, RefreshCw, X } from 'lucide-react'
import { useLocale } from '@/i18n/useT'
import { Button } from '@/components/ui/button'
import { Card, CardContent } from '@/components/ui/card'
import { rebuild, useLearning } from '@/services/learning'
import { CorpusImport } from './CorpusImport'
import { getSetting, setSetting, type HistoryRecord } from '@/services/store'
import { learningKey, readPairs, validPair, type Pair } from '@/services/personalWords'

const empty = { from: '', to: '' }
export function PersonalWords() {
  const en = useLocale() === 'en'
  const tr = (zh: string, english: string) => (en ? english : zh)
  const data = useLearning()
  const [shown, show] = useState(48)
  const [pairs, setPairs] = useState<Pair[]>([])
  const [draft, setDraft] = useState<Pair>(empty)
  const [busy, setBusy] = useState(true)
  const [message, setMessage] = useState('')
  const [reload, setReload] = useState(0)
  const from = useRef<HTMLInputElement>(null)
  const failed = tr('读取或保存失败，请刷新后重试。', 'Could not read or save. Refresh and retry.')
  useEffect(() => {
    let live = true
    setBusy(true)
    setMessage('')
    if (reload) void rebuild()
    void getSetting(learningKey, [])
      .then((saved) => {
        if (!live) return
        setPairs(readPairs(saved))
      })
      .catch(() => {
        if (live) setMessage(failed)
      })
      .finally(() => {
        if (live) setBusy(false)
      })
    return () => {
      live = false
    }
  }, [reload, failed])
  async function save(next: Pair[], notice: string) {
    if (busy || !data) return
    setBusy(true)
    try {
      await setSetting(learningKey, next)
      setPairs(next)
      setDraft(empty)
      setMessage(notice)
    } catch {
      setMessage(failed)
    } finally {
      setBusy(false)
    }
  }
  const edited = { from: draft.from.trim(), to: draft.to.trim() }
  const existing = pairs.find((p) => p.from === edited.from)
  const ready = validPair(edited) && existing?.to !== edited.to
  function choose(pair: Pair) {
    setDraft(pair)
    setMessage('')
    from.current?.focus()
  }
  const pending = data?.suggestions.filter((s) => !pairs.some((p) => p.from === s.from && p.to === s.to))
  const input =
    'min-w-0 flex-1 rounded-md border border-input-border bg-input-bg px-3 py-2 text-sm focus:border-primary focus:outline-none'
  const chip =
    'inline-flex items-center gap-1.5 rounded-md border bg-secondary/30 px-2.5 py-1.5 text-sm hover:bg-accent'
  return (
    <div className="space-y-4">
      <div className="flex items-center justify-between gap-3">
        <p className="max-w-xl text-xs leading-relaxed text-muted-foreground">
          {tr(
            '只分析本机全部历史和导入的文字，常用词自动进入热词库。历史文本的纠错建议需确认，输入框中的重复改词可自动学习，删除历史不影响已确认的规则。',
            'Uses text from all saved and imported entries on this Mac. Repeated edits in the same field can also become rules.',
          )}
        </p>
        <Button size="sm" variant="outline" disabled={busy} onClick={() => setReload((v) => v + 1)}>
          <RefreshCw className="mr-2 h-3.5 w-3.5" />
          {tr('刷新', 'Refresh')}
        </Button>
      </div>
      <ObservedEdits />
      <CorpusImport />
      <Card>
        <CardContent className="space-y-3 p-4">
          <h2 className="text-sm font-semibold">{tr('确认纠错', 'Confirm a correction')}</h2>
          <form
            className="flex items-center gap-3"
            onSubmit={(e) => {
              e.preventDefault()
              if (ready)
                void save(
                  [edited, ...pairs.filter((p) => p.from !== edited.from)],
                  tr('已保存，下次听写生效。', 'Saved for your next dictation.'),
                )
            }}
          >
            <input
              ref={from}
              aria-label={tr('识别错词', 'Misheard phrase')}
              placeholder={tr('识别错词', 'Misheard phrase')}
              maxLength={32}
              className={input}
              value={draft.from}
              onChange={(e) => {
                setDraft({ ...draft, from: e.target.value })
                setMessage('')
              }}
            />
            <ArrowRight className="h-4 w-4 text-muted-foreground" />
            <input
              aria-label={tr('正确写法', 'Correct phrase')}
              placeholder={tr('正确写法', 'Correct phrase')}
              maxLength={32}
              className={input}
              value={draft.to}
              onChange={(e) => {
                setDraft({ ...draft, to: e.target.value })
                setMessage('')
              }}
            />
            <Button type="submit" size="sm" disabled={!ready || busy || !data}>
              {existing ? tr('更新规则', 'Update rule') : tr('确认使用', 'Confirm')}
            </Button>
          </form>
          <p className="text-xs text-muted-foreground">
            {existing
              ? tr('当前写法为 ', 'Current spelling is ') + existing.to
              : tr(
                  '每项 2 至 32 个字，建议带上前后词，避免误改同音词。',
                  'Use 2–32 characters. Include context to avoid unwanted matches.',
                )}
          </p>
          {pending && pending.length > 0 && (
            <>
              <h3 className="text-xs font-medium">
                {tr('来自历史纠正，点选后可修改', 'From your edits. Select to review.')}
              </h3>
              <div className="flex flex-wrap gap-2">
                {pending.slice(0, shown).map((p) => (
                  <button key={JSON.stringify(p)} className={chip} onClick={() => choose({ from: p.from, to: p.to })}>
                    {p.from} → {p.to}
                    <span className="text-xs text-muted-foreground">×{p.count}</span>
                  </button>
                ))}
              </div>
            </>
          )}
          {message && (
            <p role="status" className="text-xs font-medium">
              {message}
            </p>
          )}
        </CardContent>
      </Card>
      <Card>
        <CardContent className="space-y-3 p-4">
          <h2 className="text-sm font-semibold">
            {tr('常用词', 'Frequent words')}{' '}
            <span className="ml-2 text-xs font-normal text-muted-foreground">
              {data && (en ? data.used + ' entries' : data.used + ' 条记录')}
            </span>
          </h2>
          <p className="text-xs text-muted-foreground">
            {data.failed
              ? failed
              : data.busy
                ? tr('分析中…', 'Analysing…')
                : !data.used
                  ? tr(
                      '还没有听写文字。开启历史记录后即可分析，无需保留录音。',
                      'Turn on history to collect dictation text. Saving audio is optional.',
                    )
                  : tr(
                      '显示在至少两条记录中出现的词和总次数。点选正确的词，再填它常被听成什么。',
                      'Words found in two or more entries, with total counts. Select a word and enter how it was misheard.',
                    )}
          </p>
          <div className="flex flex-wrap gap-2">
            {data?.words.slice(0, shown).map((w) => (
              <button key={w.word} className={chip} onClick={() => choose({ from: '', to: w.word })}>
                {w.word}
                <span className="text-xs tabular-nums text-muted-foreground">{w.count}</span>
              </button>
            ))}
          </div>
        </CardContent>
      </Card>
      <Card>
        <CardContent className="space-y-3 p-4">
          <h2 className="text-sm font-semibold">
            {tr('已确认', 'Confirmed')} · {pairs.length}
          </h2>
          {!pairs.length && (
            <p className="text-xs text-muted-foreground">
              {tr(
                '在历史记录里展开一条听写，点击「纠正识别」，就能在这里查看建议。',
                'Expand a history entry and correct its transcript to get suggestions here.',
              )}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            {pairs.slice(0, shown).map((p) => (
              <div key={p.from} className={chip}>
                <button onClick={() => choose(p)}>
                  {p.from} → {p.to}
                </button>
                <button
                  disabled={busy || !data}
                  aria-label={tr('删除规则 ', 'Remove rule ') + p.from}
                  className="rounded p-1 hover:bg-destructive/10 hover:text-destructive"
                  onClick={() =>
                    void save(
                      pairs.filter((x) => x.from !== p.from),
                      tr('已删除规则。', 'Rule removed.'),
                    )
                  }
                >
                  <X className="h-3.5 w-3.5" />
                </button>
              </div>
            ))}
          </div>
        </CardContent>
      </Card>
      {Math.max(pending?.length ?? 0, data.words.length, pairs.length) > shown && (
        <Button variant="outline" onClick={() => show(shown + 64)}>
          {tr('显示更多', 'Show more')}
        </Button>
      )}
    </div>
  )
}
