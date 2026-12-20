import { useState } from 'react'
import { useLocale } from '@/i18n/useT'
import { Card, CardContent } from '@/components/ui/card'
import { Switch } from '@/components/ui/switch'
import { Button } from '@/components/ui/button'
import { enableEdits, manageEdit, useObserved, eligible } from '@/services/editLearning'
import { useLearning } from '@/services/learning'
export function ObservedEdits({ compact = false }: { compact?: boolean }) {
  const { enabled, rows, failed } = useObserved()
  const { excluded, enabled: learning } = useLearning()
  const [size, expand] = useState(8)
  const en = useLocale() === 'en',
    t = (zh: string, english: string) => (en ? english : zh)
  const ready = new Set(eligible(rows, [], excluded))
  if (compact && !rows.length) return null
  return (
    <Card className="mb-4">
      <CardContent className="space-y-3 p-4">
        <div className="flex items-center justify-between">
          <h2 className="text-sm font-semibold" id="auto-edit-title">
            {t('听写纠错', 'Dictation corrections')} · {rows.length}
          </h2>
          <Switch checked={enabled} onChange={() => void enableEdits(!enabled)} labelledBy="auto-edit-title" />
        </div>
        <p className="text-xs leading-relaxed text-muted-foreground">
          {t(
            '在原输入框内，粘贴后 90 秒内识别选中改说、键盘替换和删除重输。仅保存短词对。首次用作热词，三次独立纠正后自动替换。手动规则优先。',
            'For 90 seconds after dictation, learn short corrections in the same field by voice, typing, or retyping. A first edit suggests a hotword. Three matching edits enable replacement. Manual rules take priority.',
          )}
        </p>
        {(!learning || !enabled) && (
          <p className="text-xs text-muted-foreground">
            {t('自动纠错已暂停，原有记录保留。', 'Automatic correction paused. Saved pairs retained.')}
          </p>
        )}
        {failed && <p role="alert">{t('本机纠错未能读写。', 'Could not access saved corrections.')}</p>}
        {rows.slice(0, size).map((r) => (
          <div className="flex items-center gap-2 border-t pt-2 text-sm" key={r.from + '|' + r.to}>
            <div className="min-w-0 flex-1 break-words">
              <span className="text-muted-foreground">{r.from}</span> → <strong>{r.to}</strong>
              <div className="text-xs text-muted-foreground">
                {r.method === 'voice'
                  ? t('改说', 'Voice')
                  : r.method === 'retype'
                    ? t('重输', 'Retyped')
                    : t('键盘', 'Keyboard')}{' '}
                · {r.count} {t('次', 'edits')} ·{' '}
                {!enabled || !learning || r.paused
                  ? t('已暂停', 'Paused')
                  : !ready.has(r)
                    ? t('冲突或已排除', 'Conflict or excluded')
                    : r.count >= 3
                      ? t('自动替换', 'Auto-replace')
                      : t('热词候选', 'Hotword')}
              </div>
            </div>
            <Button variant="outline" size="sm" onClick={() => void manageEdit(r, 'pause')}>
              {r.paused ? t('恢复', 'Resume') : t('暂停', 'Pause')}
            </Button>
            <Button variant="ghost" size="sm" onClick={() => void manageEdit(r, 'remove')}>
              {t('删除', 'Remove')}
            </Button>
          </div>
        ))}
        {rows.length > size && (
          <Button variant="ghost" size="sm" onClick={() => expand(size + 20)}>
            {t('显示更多', 'Show more')}
          </Button>
        )}
      </CardContent>
    </Card>
  )
}
