import { useEffect, useState } from 'react'
import {
  defaults,
  scenes,
  phraseKey,
  renderPhrase,
  validPhrases,
  type Phrase,
  type Scene,
  type ScenePrefs,
} from '@/services/dictationTools'
import { getSetting, setSetting } from '@/services/store'

const input = 'rounded-md border bg-background px-3 py-2 w-full text-sm'
const action = 'rounded-md bg-primary px-4 py-2 text-primary-foreground disabled:opacity-40'
const blank: Phrase = { trigger: '', body: '', enabled: true }
export function DictationPanel({ view }: { view: 'scenes' | 'phrases' }) {
  const [prefs, setPrefs] = useState(defaults)
  const [items, setItems] = useState<Phrase[]>([])
  const [draft, setDraft] = useState(blank)
  const [index, setIndex] = useState(-1)
  const [message, setMessage] = useState('')
  const [ready, setReady] = useState(false)
  useEffect(() => {
    void Promise.all([getSetting('localScenes', defaults), getSetting('localPhrases', [])])
      .then(([s, p]) => {
        setPrefs(s)
        setItems(validPhrases(p))
        setReady(true)
      })
      .catch(() => setMessage('读取失败，请重新打开词典'))
  }, [])
  useEffect(() => setMessage(''), [view])
  async function save(rows?: Phrase[]) {
    try {
      if (rows) {
        await setSetting('localPhrases', rows)
        setItems(rows)
        setDraft(blank)
        setIndex(-1)
      } else await setSetting('localScenes', prefs)
      setMessage('已保存在本机')
    } catch {
      setMessage('保存失败，请重试')
    }
  }
  const key = phraseKey(draft.trigger)
  const duplicate = items.some((p, i) => i !== index && key === phraseKey(p.trigger))
  return (
    <section className="min-h-0 flex-1 overflow-y-auto text-sm">
      <div className="max-w-2xl space-y-4 py-3 pr-4">
        {!ready ? null : view === 'scenes' ? (
          <>
            <h2 className="font-semibold">按停止录音时的输入位置切换语境</h2>
            <p className="text-xs text-muted-foreground">
              根据应用和系统提供的界面标签识别，不截屏。无法区分同一应用里的画布和聊天时，可手动指定。Fun-ASR Nano
              会参考下列词，本机 AI 整理也会参考语境。
            </p>
            <select
              aria-label="识别语境"
              className={input}
              value={prefs.mode}
              onChange={(e) => {
                setMessage('')
                setPrefs({ ...prefs, mode: e.target.value as ScenePrefs['mode'] })
              }}
            >
              <option value="auto">自动识别</option>
              {Object.entries(scenes).map(([k, v]) => (
                <option key={k} value={k}>
                  {v.name}
                </option>
              ))}
              <option value="off">关闭语境提示</option>
            </select>
            {(Object.keys(scenes) as Scene[]).map((k) => (
              <label key={k} className="block space-y-1">
                <span>{scenes[k].name}</span>
                <input
                  className={input}
                  value={prefs.terms?.[k] ?? scenes[k].terms}
                  onChange={(e) => {
                    setMessage('')
                    setPrefs({ ...prefs, terms: { ...prefs.terms, [k]: e.target.value } })
                  }}
                />
              </label>
            ))}
            <p className="text-xs text-muted-foreground">
              用空格或逗号分隔，每种语境优先取前 8 个不同的词，与词典共用提示长度。
            </p>
            <button className={action} onClick={() => void save()}>
              保存语境
            </button>
            <button
              className="ml-4"
              onClick={() => {
                setPrefs(defaults)
                setMessage('请保存以应用默认值')
              }}
            >
              恢复默认
            </button>
          </>
        ) : (
          <>
            <h2 className="font-semibold">{index < 0 ? '新增语音快捷短语' : '编辑语音快捷短语'}</h2>
            <p className="text-xs text-muted-foreground">
              单独说出触发词才会展开。例如说“客户跟进”，插入下面整段文字。请避免保存密码等敏感信息。
            </p>
            <input
              className={input}
              placeholder="触发词，例如 客户跟进"
              value={draft.trigger}
              onChange={(e) => {
                setMessage('')
                setDraft({ ...draft, trigger: e.target.value })
              }}
            />
            <textarea
              className={input}
              rows={4}
              placeholder="要插入的内容，支持换行、**粗体**、*斜体*、- 列表和 [标题](https://…)"
              value={draft.body}
              onChange={(e) => {
                setMessage('')
                setDraft({ ...draft, body: e.target.value })
              }}
            />
            {draft.body && (
              <div className="rounded-lg bg-muted p-3">
                <div className="mb-2 text-xs text-muted-foreground">纯文本预览 · 支持富文本的应用也可接收格式</div>
                <div className="whitespace-pre-wrap break-words">{renderPhrase(draft.body).text}</div>
              </div>
            )}
            <button
              className={action}
              disabled={!key || duplicate || !draft.body.trim()}
              onClick={() => void save(index < 0 ? [...items, draft] : items.map((p, i) => (i === index ? draft : p)))}
            >
              {index < 0 ? '添加短语' : '保存修改'}
            </button>
            {index >= 0 && (
              <button
                className="ml-4"
                onClick={() => {
                  setIndex(-1)
                  setDraft(blank)
                }}
              >
                取消
              </button>
            )}
            {duplicate && <span className="ml-3 text-destructive">触发词已存在</span>}
            {items.map((p, i) => (
              <div key={i} className="flex items-center gap-4 border-t py-3">
                <div className="min-w-0 flex-1">
                  <div className="truncate font-medium">{p.trigger}</div>
                  <p className="truncate text-xs text-muted-foreground">{p.body}</p>
                </div>
                <button
                  disabled={index >= 0}
                  onClick={() => void save(items.map((row, j) => (i === j ? { ...row, enabled: !row.enabled } : row)))}
                >
                  {p.enabled ? '停用' : '启用'}
                </button>
                <button
                  onClick={() => {
                    setDraft(p)
                    setIndex(i)
                    setMessage('')
                  }}
                >
                  编辑
                </button>
                <button
                  disabled={index >= 0}
                  className="text-destructive"
                  onClick={() => void save(items.filter((_, j) => j !== i))}
                >
                  删除
                </button>
              </div>
            ))}
          </>
        )}
        <p role="status" className="text-xs text-muted-foreground">
          {message}
        </p>
      </div>
    </section>
  )
}
