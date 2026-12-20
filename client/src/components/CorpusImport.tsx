import { useState, useMemo } from 'react'
import { getSetting } from '@/services/store'
import { localTranscribeRaw } from '@/services/bridge'
import { useLocale } from '@/i18n/useT'
import { parseFile, examples, type Table } from '@/services/corpus'
import { recognitionWords, importExamples, clearImports, useLearning } from '@/services/learning'
import { Button } from '@/components/ui/button'
import { Card, CardContent } from '@/components/ui/card'

// Only the selected file enters the decoder. No player, microphone or network.
async function transcribeFile(file: File, progress: (n: number) => void) {
  const ctx = new OfflineAudioContext(1, 1, 16000)
  const audio = await ctx.decodeAudioData(await file.arrayBuffer())
  const channels = Array.from({ length: audio.numberOfChannels }, (_, i) => audio.getChannelData(i))
  const [modelId, accelerator, gpuDevice, language] = await Promise.all([
    getSetting('localAsr.modelId', 'sensevoice-small-gguf'),
    getSetting('localAsr.accelerator', 'cpu'),
    getSetting('localAsr.gpuDevice', ''),
    getSetting('localAsr.language', 'auto'),
  ])
  const hotwords =
    modelId === 'funasr-nano-2512-gguf'
      ? await recognitionWords(await getSetting<string[]>('hotwords', []))
      : []
  const lines: string[] = []
  const span = 16000 * 60
  for (let pos = 0; pos < audio.length; pos += span) {
    const samples = new Int16Array(Math.min(span, audio.length - pos))
    for (let j = 0; j < samples.length; j++) {
      let x = 0
      for (const channel of channels) x += channel[pos + j]
      samples[j] = Math.round(Math.max(-1, Math.min(1, x / channels.length)) * 32767)
    }
    const { text } = await localTranscribeRaw(new Uint8Array(samples.buffer), {
      modelId,
      accelerator,
      gpuDevice,
      language,
      hotwords,
    })
    if (text?.trim()) lines.push(text)
    progress(Math.round(((pos + samples.length) * 100) / audio.length))
  }
  return parseFile('transcript.txt', lines.join('\n'))
}
export function CorpusImport() {
  const en = useLocale() === 'en',
    t = (z: string, e: string) => (en ? e : z)
  const { imported } = useLearning()
  const [table, setTable] = useState<Table>()
  const [raw, setRaw] = useState('')
  const [message, msg] = useState('')
  const [busy, setBusy] = useState(false)
  const [clear, ask] = useState(false)
  const batch = useMemo(() => (table ? examples(table) : []), [table])
  async function load(f: File) {
    setBusy(true)
    setTable(undefined)
    ask(false)
    try {
      const audio = /\.(mp3|wav|aac|m4a|flac|ogg|aiff|mp4|webm)$/i.test(f.name)
      msg(audio ? t('正在本机转写…', 'Transcribing locally…') : t('读取中…', 'Reading…'))
      const result = audio
        ? await transcribeFile(f, (n) => msg(t('本机转写 ', 'Transcribing ') + n + '%'))
        : parseFile(f.name, new TextDecoder('utf-8', { fatal: true }).decode(await f.arrayBuffer()))
      if (!result.rows.length) throw Error()
      setTable(result)
      msg('')
    } catch {
      msg(
        t(
          '未能读取。请检查音频编码，或使用 UTF-8 文本和带表头的表格。',
          'Unable to read. Check the audio codec, UTF-8 encoding or column headers.',
        ),
      )
    } finally {
      setBusy(false)
    }
  }
  async function save(remove = false) {
    setBusy(true)
    try {
      if (remove) {
        await clearImports()
        msg(t('已清空导入文字，保留听写记录和确认规则。', 'Cleared imports only.'))
        ask(false)
      } else {
        const n = await importExamples(batch, (n) => msg(n + ' / ' + batch.length))
        msg(
          en
            ? 'Added ' + n + ', skipped ' + (batch.length - n) + ' duplicates.'
            : '已导入 ' + n + ' 条，跳过重复 ' + (batch.length - n) + ' 条。',
        )
        setTable(undefined)
        setRaw('')
      }
    } catch {
      msg(t('操作未完成。请重试，已导入记录会去重。', 'Could not finish. Retry safely to skip duplicates.'))
    } finally {
      setBusy(false)
    }
  }
  return (
    <Card>
      <CardContent className="space-y-3 p-4">
        <div className="flex items-center justify-between">
          <h2 className="text-sm font-semibold">
            {t('导入学习资料', 'Import examples')} · {imported}
          </h2>
          {imported > 0 && (
            <div className="flex items-center gap-1">
              {clear && (
                <Button size="sm" variant="ghost" disabled={busy} onClick={() => ask(false)}>
                  {t('取消', 'Cancel')}
                </Button>
              )}
              <Button
                size="sm"
                variant={clear ? 'destructive' : 'ghost'}
                disabled={busy}
                onClick={() => (clear ? void save(true) : ask(true))}
              >
                {clear ? t('确认清空导入文字', 'Confirm clearing imports') : t('清空导入', 'Clear imports')}
              </Button>
            </div>
          )}
        </div>
        <p className="text-xs leading-relaxed text-muted-foreground">
          {t(
            '支持 TXT、CSV、TSV、JSON、JSONL、SRT、VTT 和本机可解码的音频。表格首行为列名。仅在本机保存选定的文字，音频转写后不复制原文件。导入的纠错仍需确认。',
            'Choose UTF-8 text, CSV/TSV with headers, JSON, JSONL, subtitles or local audio. Only the selected text is saved on this Mac. Corrections need review.',
          )}
        </p>
        {!table && (
          <>
            <textarea
              disabled={busy}
              rows={2}
              className="w-full rounded border bg-input-bg p-2 text-sm"
              placeholder={t('也可以直接粘贴文字，每行一条', 'Or paste text, one entry per line')}
              value={raw}
              onChange={(e) => setRaw(e.target.value)}
            />
            <div className="flex items-center gap-2">
              <label className="relative cursor-pointer rounded-md bg-primary px-3 py-2 text-xs font-medium text-primary-foreground">
                {t('选择本地文件', 'Choose local file')}
                <input
                  type="file"
                  disabled={busy}
                  className="absolute inset-0 w-full cursor-pointer opacity-0"
                  onChange={(e) => {
                    const f = e.target.files?.[0]
                    e.target.value = ''
                    if (f) void load(f)
                  }}
                />
              </label>
              <Button
                size="sm"
                variant="outline"
                disabled={busy || !raw.trim()}
                onClick={() => {
                  msg('')
                  setTable(parseFile('paste.txt', raw))
                }}
              >
                {t('预览粘贴内容', 'Preview pasted text')}
              </Button>
            </div>
          </>
        )}
        {table && (
          <>
            <div className="flex gap-4 text-xs">
              {(['source', 'target'] as const).map((k) => (
                <label key={k}>
                  {k === 'source' ? t('原文列', 'Text') : t('纠正列', 'Correction')}
                  <select
                    className="ml-2 max-w-44 rounded border bg-input-bg p-1"
                    disabled={busy}
                    value={table[k]}
                    onChange={(e) => setTable({ ...table, [k]: e.target.value })}
                  >
                    {k === 'target' && <option value="">{t('不使用', 'None')}</option>}
                    {table.fields.map((x) => (
                      <option key={x} value={x}>
                        {x}
                      </option>
                    ))}
                  </select>
                </label>
              ))}
            </div>
            <div className="max-h-32 overflow-auto rounded bg-secondary/40 p-2 text-xs">
              {batch.slice(0, 3).map((v, i) => (
                <p className="truncate py-1" key={i}>
                  {v.original}
                  {v.corrected ? ' → ' + v.corrected : ''}
                </p>
              ))}
            </div>
            <Button
              size="sm"
              disabled={busy || !batch.length || table.source === table.target}
              onClick={() => void save()}
            >
              {t('确认导入', 'Import')} · {batch.length}
            </Button>
            <Button
              size="sm"
              variant="ghost"
              disabled={busy}
              onClick={() => {
                setTable(undefined)
                msg('')
              }}
            >
              {t('取消', 'Cancel')}
            </Button>
          </>
        )}
        {message && (
          <p role="status" className="text-xs">
            {message}
          </p>
        )}
      </CardContent>
    </Card>
  )
}
