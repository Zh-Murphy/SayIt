import { useObserved, eligible } from '@/services/editLearning'
import { useEffect, useState } from 'react'
import { useLocale } from '@/i18n/useT'
import { getSetting } from '@/services/store'
import { useLearning, preferences } from '@/services/learning'
import { Card, CardContent } from '@/components/ui/card'
import { Switch } from '@/components/ui/switch'
export function LearnedHotwords({ search }: { search: string }) {
  const { words, excluded, enabled, busy, failed, used } = useLearning()
  const en = useLocale() === 'en',
    t = (a: string, b: string) => (en ? b : a)
  const [model, setModel] = useState(''),
    [max, show] = useState(32),
    [err, error] = useState(false)
  const [removed, viewRemoved] = useState(false)
  useEffect(() => {
    void getSetting('localAsr.modelId', '')
      .then(setModel)
      .catch(() => error(true))
  }, [])
  const blocked = new Set(excluded)
  const observed = useObserved()
  const promoted =
    observed.enabled && enabled
      ? eligible(observed.rows).map((r) => ({ word: r.to, count: r.count, records: r.count }))
      : []
  const merged = Array.from(new Map([...words, ...promoted].map((w) => [w.word, w])).values())
  const priority = new Set(promoted.map((w) => w.word))
  merged.sort((a, b) => Number(priority.has(b.word)) - Number(priority.has(a.word)))
  const list = merged.filter(
    (w) => blocked.has(w.word) === removed && w.word.toLowerCase().includes(search.toLowerCase()),
  )
  const active = merged.filter((w) => !blocked.has(w.word)).length
  const save = (delta: Parameters<typeof preferences>[0]) => {
    error(false)
    void preferences(delta).catch(() => error(true))
  }
  return (
    <Card className="mb-4">
      <CardContent className="space-y-3 p-4">
        <div className="flex items-center justify-between">
          <h2 id="learned-terms" className="text-sm font-semibold">
            {t('自动热词', 'Learned hotwords')} · {active}
          </h2>
          <Switch checked={enabled} onChange={() => save({ enabled: !enabled })} labelledBy="learned-terms" />
        </div>
        <p className="text-xs leading-relaxed text-muted-foreground">
          {busy
            ? t('正在分析全部记录…', 'Analysing all records…')
            : en
              ? 'From ' + used + ' entries. '
              : '来自 ' + used + ' 条记录。'}
          {model === 'funasr-nano-2512-gguf'
            ? t(
                'Fun-ASR Nano 优先参考已确认的正确写法、手动热词和近期高频词。每次最多选 24 个，避免干扰。',
                'Fun-ASR Nano uses up to 24 terms per utterance from corrections, manual and frequent words.',
              )
            : t('请切换到 Fun-ASR Nano 使用识别热词。', 'Switch to Fun-ASR Nano for recognition hints.')}
          {t('点词可排除或恢复。', ' Select terms to exclude or restore them.')}
        </p>
        {(failed || err) && (
          <p className="text-xs text-destructive">
            {t('读写失败，请到本机学习刷新。', 'Failed to update. Refresh Personal words.')}
          </p>
        )}
        <div className="flex flex-wrap gap-2">
          {list.slice(0, max).map(({ word, count }) => (
            <button
              key={word}
              className="rounded-md border bg-secondary/40 px-2 py-1 text-xs hover:bg-accent"
              onClick={() => save({ excluded: removed ? excluded.filter((w) => w !== word) : [...excluded, word] })}
            >
              {word}{' '}
              <span className="text-muted-foreground">
                {count} {removed ? '+' : '×'}
              </span>
            </button>
          ))}
        </div>
        <div className="flex gap-4 text-xs text-primary">
          {list.length > max && <button onClick={() => show(max + 64)}>{t('显示更多', 'More')}</button>}
          {(removed || excluded.length > 0) && (
            <button onClick={() => viewRemoved(!removed)}>
              {removed ? t('查看自动热词', 'Active') : t('已排除', 'Excluded')}
            </button>
          )}
        </div>
      </CardContent>
    </Card>
  )
}
