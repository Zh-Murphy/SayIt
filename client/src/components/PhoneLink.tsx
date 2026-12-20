import { useState, useEffect } from 'react'
import { Button } from '@/components/ui/button'
import { phoneStatus, publishPhoneRules, type LinkStatus } from '@/services/phone'
import { invoke } from '@tauri-apps/api/core'
import { getTextReplacements, saveTextReplacements, type TextReplacementRule } from '@/services/textReplacement'
import { getSetting } from '@/services/store'
export function PhoneLink() {
  const [state, setState] = useState<LinkStatus>()
  const [qr, setQR] = useState('')
  const [error, report] = useState('')
  const [words, setWords] = useState<string[]>([])
  const [imported, setImported] = useState('')
  const [pending, setPending] = useState<TextReplacementRule[]>([])
  async function loadFile(file: File) {
    report('')
    setPending([])
    setImported('')
    try {
      if (file.size > 8 * 1024 * 1024) throw Error('请选择不超过 8 MB 的文件')
      const bytes = Array.from(new Uint8Array(await file.arrayBuffer()))
      const list = await invoke<TextReplacementRule[]>('apple_replacements', { bytes })
      setPending(list)
    } catch (e) {
      report(String(e))
    }
  }
  async function merge() {
    setBusy(true)
    try {
      const existing = await getTextReplacements()
      const keys = new Set(existing.map((x) => x.from))
      const additions = pending.filter((item) => {
        if (keys.has(item.from)) return false
        keys.add(item.from)
        return true
      })
      if (additions.length) await saveTextReplacements([...existing, ...additions])
      setImported('已导入 ' + additions.length + ' 条，跳过重复 ' + (pending.length - additions.length) + ' 条。')
      setPending([])
      await publishPhoneRules()
    } catch (e) {
      report(String(e))
    } finally {
      setBusy(false)
    }
  }
  const [busy, setBusy] = useState(false)
  useEffect(() => {
    let active = true
    async function check() {
      try {
        const s = await phoneStatus()
        const w = await getSetting<string[]>('iphone.personal', [])
        if (active) {
          setState(s)
          setWords(w)
        }
      } catch {
        if (active) report('未能读取联动状态')
      }
    }
    void check()
    const interval = setInterval(check, 3000)
    return () => {
      active = false
      clearInterval(interval)
    }
  }, [])
  useEffect(() => {
    if (!qr) return
    const hide = () => setQR('')
    const timer = setTimeout(hide, 60000)
    window.addEventListener('blur', hide)
    return () => {
      clearTimeout(timer)
      window.removeEventListener('blur', hide)
    }
  }, [qr])
  async function change(action: string) {
    report('')
    setBusy(true)
    try {
      const s = await phoneStatus(action)
      setState(s)
      setQR(s.qr || '')
      if (s.enabled) await publishPhoneRules()
    } catch (e) {
      report(String(e))
    } finally {
      setBusy(false)
    }
  }
  return (
    <section className="space-y-4 p-4 max-w-2xl">
      <h2 className="font-semibold">iPhone 联动</h2>
      <p className="text-sm text-muted-foreground">
        在同一局域网内，已配对的手机可使用本机语音模型。两端自动同步听写文字，手机接收热词、纠错规则和快捷短语。历史录音不会同步。
      </p>
      <p role="status" className="text-sm">
        {!state
          ? '正在读取…'
          : !state.enabled
            ? '已关闭'
            : !state.ready
              ? '等待本地网络权限或网络恢复'
              : state.last
                ? '最近连接 · ' + new Date(state.last * 1000).toLocaleString()
                : '等待 iPhone 连接'}
      </p>
      <div className="flex gap-2">
        {state && !state.enabled && (
          <Button disabled={busy} onClick={() => change('enable')}>
            开启并显示配对码
          </Button>
        )}
        {state?.enabled && (
          <>
            <Button disabled={busy} onClick={() => (qr ? setQR('') : change('show'))}>
              {qr ? '隐藏配对码' : '显示配对码'}
            </Button>
            <Button variant="outline" disabled={busy} onClick={() => change('disable')}>
              关闭并撤销配对
            </Button>
          </>
        )}
      </div>
      {error && <p role="alert">{error}</p>}
      {qr && (
        <div className="space-y-2">
          <img
            alt="SayIt iPhone 私密配对二维码"
            className="bg-white p-4 rounded-xl w-56"
            src={'data:image/png;base64,' + qr}
          />
          <p className="text-sm">请在 iPhone 的 SayIt 里扫码。配对码包含访问凭据，请勿分享。60 秒后自动隐藏。</p>
        </div>
      )}
      {!!words.length && (
        <div className="text-sm break-words">
          <h3>来自 iPhone 的热词</h3>
          {words.join(' · ')}
        </div>
      )}
      <div className="border-t pt-4 space-y-2">
        <h3 className="font-medium">导入苹果文本替换</h3>
        <p className="text-sm text-muted-foreground">
          在 Mac 系统设置的「键盘 → 文本替换」中选中需要的条目，拖到桌面，再选择导出的 plist
          文件。保留已有规则，配对后会同步给手机。
        </p>
        <input
          aria-label="选择苹果文本替换文件"
          type="file"
          accept=".plist"
          disabled={busy}
          onChange={(e) => {
            const f = e.currentTarget.files?.[0]
            if (f) void loadFile(f)
            e.currentTarget.value = ''
          }}
        />
        {pending.length > 0 && (
          <div className="space-y-2">
            <p className="text-sm">预览 · {pending.length} 条</p>
            <ul className="max-h-40 overflow-y-auto text-sm break-words">
              {pending.map((p) => (
                <li key={p.id}>
                  {p.from} → {p.to}
                </li>
              ))}
            </ul>
            <Button disabled={busy} onClick={merge}>
              合并到文本替换
            </Button>
            <Button variant="outline" disabled={busy} onClick={() => setPending([])}>
              取消
            </Button>
          </div>
        )}
        <p role="status" className="text-sm">
          {imported}
        </p>
      </div>
    </section>
  )
}
