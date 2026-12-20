import { useCallback, useEffect, useRef, useState } from 'react'
import { AlertTriangle, Check, Info, Loader2, Pause, Play, RotateCcw } from 'lucide-react'
import { Modal } from '@/components/ui/modal'
import { Button } from '@/components/ui/button'
import * as bridge from '@/services/bridge'
import { type HistoryRecord } from '@/services/store'
import { normalizeForDiff } from '@/lib/asrDiff'
import { t, getLocale } from '@/i18n'
import { useT } from '@/i18n/useT'
import { useRecordingPlayback } from './useRecordingPlayback'
import { AudioProgressBar } from './AudioProgressBar'
import { AsrDiffPreview } from './AsrDiffPreview'

const EDITOR_MAX_HEIGHT_PX = 200

export function AsrCorrectionDialog({
  record,
  onClose,
  onSubmitted,
}: {
  record: HistoryRecord
  onClose: () => void
  onSubmitted: (patch: Partial<HistoryRecord>) => Promise<void> | void
}) {
  useT()
  const originalText = record.asrText || ''
  const [correctedText, setCorrectedText] = useState(record.asrCorrectedText || originalText)
  const [audioState, setAudioState] = useState<'checking' | 'ok' | 'missing'>('checking')
  const [submitting, setSubmitting] = useState(false)
  const [error, setError] = useState('')
  const editorRef = useRef<HTMLTextAreaElement | null>(null)
  // 用记录里存的音频时长做初值，这样没点播放也能看到总长（audioDurationSec 是音频真实
  // 长度，durationSec 是按住快捷键的时长，只在老记录缺前者时兜底）
  const playback = useRecordingPlayback(
    record.audioFilePath,
    record.audioDurationSec || record.durationSec || 0,
  )

  useEffect(() => {
    let alive = true
    void (async () => {
      const path = record.audioFilePath
      if (!path) {
        if (alive) setAudioState('missing')
        return
      }
      const exists = await bridge.audioFileExists(path).catch(() => false)
      if (alive) setAudioState(exists ? 'ok' : 'missing')
    })()
    return () => {
      alive = false
    }
  }, [record.audioFilePath])

  /**
   * 让可编辑框跟着内容长高，行为对齐上面那块只读的「识别原文」：一行内容就是一行高，
   * 到上限后内部滚动。
   *
   * 不用 `rows={行数}` 那种算法：`rows` 只数换行符，一段没有换行但会折行的长文本
   * 仍然只算一行，框会比内容矮一大截。所以按 scrollHeight 实测。
   *
   * `+ extra` 是上下边框：box-sizing 是 border-box，height 含边框而 scrollHeight 不含，
   * 少了它每次都会矮 2px，于是内容一进来就立刻出现滚动条。
   */
  useEffect(() => {
    const el = editorRef.current
    if (!el) return
    el.style.height = 'auto'
    const extra = el.offsetHeight - el.clientHeight
    el.style.height = `${Math.min(el.scrollHeight + extra, EDITOR_MAX_HEIGHT_PX)}px`
  }, [correctedText])

  const changed = normalizeForDiff(originalText) !== normalizeForDiff(correctedText)
  const canSubmit =
    !submitting &&
    !!correctedText.trim() &&
    normalizeForDiff(correctedText) !== normalizeForDiff(record.asrCorrectedText || originalText)
  const handleSubmit = async () => {
    if (!canSubmit) return
    setSubmitting(true)
    try {
      await onSubmitted({
        asrCorrectedText: changed ? normalizeForDiff(correctedText) : null,
        asrCorrectionId: null,
        asrCorrectionSubmittedAt: null,
      })
      onClose()
    } catch {
      setError(getLocale() === 'en' ? 'Could not save. Try again.' : '保存失败，请重试。')
      setSubmitting(false)
    }
  }
  return (
    <Modal title={t('asrCorrection.title')} onClose={onClose} showCloseButton panelClassName="w-[620px]">
      <div className="mt-3 space-y-3">
        {/* 录音 */}
        {audioState === 'missing' ? (
          <div className="flex items-start gap-2 rounded-md border border-border bg-muted/40 px-2.5 py-2 text-xs text-muted-foreground">
            <AlertTriangle className="mt-0.5 h-3.5 w-3.5 shrink-0 text-amber-500" aria-hidden />
            <span>{getLocale() === 'en' ? 'No audio saved' : '未保留录音'}</span>
          </div>
        ) : (
          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={() => {
                void playback.toggle()
              }}
              disabled={playback.loading || audioState !== 'ok'}
              className="flex h-8 w-8 shrink-0 items-center justify-center rounded-md border border-border hover:bg-accent disabled:opacity-50"
              aria-label={playback.playing ? t('record.pause') : t('record.play')}
            >
              {playback.loading ? (
                <Loader2 className="h-3.5 w-3.5 animate-spin text-muted-foreground" aria-hidden />
              ) : playback.playing ? (
                <Pause className="h-3.5 w-3.5 text-primary" aria-hidden />
              ) : (
                <Play className="h-3.5 w-3.5 text-muted-foreground" aria-hidden />
              )}
            </button>
            <AudioProgressBar playback={playback} className="min-w-0 flex-1" />
          </div>
        )}

        {/* 识别原文 + 改动标记合成一块。
            原本是"只读原文"和"改动预览"两个框，但 diff 本身就包含完整原文（删掉的部分
            带删除线），两个框摆在一起是同一段话看两遍 —— 连上可编辑框一共三个框，
            光是找"我该在哪儿打字"就要费一下。合成一块之后只剩「看」和「改」两块。 */}
        <AsrDiffPreview original={originalText} corrected={correctedText} />

        {/* 正确文本（可编辑） */}
        <div>
          <div className="mb-1 flex items-center justify-between gap-2">
            <label htmlFor="asr-correction-input" className="block text-xs font-medium text-foreground">
              {t('asrCorrection.correctedLabel')}
            </label>
            {/* 改乱了想重来时不用手抄一遍原文 */}
            <button
              type="button"
              onClick={() => setCorrectedText(originalText)}
              disabled={!changed || submitting}
              className="flex items-center gap-1 rounded px-1.5 py-0.5 text-[11px] text-muted-foreground transition-colors hover:bg-accent hover:text-foreground disabled:pointer-events-none disabled:opacity-40"
            >
              <RotateCcw className="h-3 w-3" aria-hidden />
              {t('asrCorrection.reset')}
            </button>
          </div>
          {/* 内边距/字号/行高与「识别原文」那块保持一致，两块才对得齐；
              高度交给上面那个 effect 算，所以关掉手动拖拽（拖完一打字就会被算回去）。 */}
          <textarea
            ref={editorRef}
            id="asr-correction-input"
            data-modal-autofocus
            value={correctedText}
            onChange={(e) => setCorrectedText(e.target.value)}
            disabled={submitting}
            rows={1}
            className="w-full resize-none overflow-y-auto rounded-md border border-input-border bg-input-bg px-2.5 py-2 text-sm leading-relaxed focus:border-input-focus-border focus:outline-none disabled:opacity-60"
          />
          <p className="mt-1 text-xs text-muted-foreground">
            {getLocale() === 'en'
              ? 'Saved on this Mac. Review suggestions in Dictionary → Personal words.'
              : '仅保存在本机。到「词典 → 本机学习」确认纠错建议后，才会用于新听写。'}
          </p>
        </div>
        {error && (
          <p role="alert" className="text-xs text-destructive">
            {error}
          </p>
        )}
        <div className="flex justify-end gap-2">
          <Button size="sm" variant="ghost" onClick={onClose}>
            {t('common.cancel')}
          </Button>
          <Button size="sm" onClick={handleSubmit} disabled={!canSubmit}>
            {getLocale() === 'en' ? 'Save' : '保存纠正'}
          </Button>
        </div>
      </div>
    </Modal>
  )
}
