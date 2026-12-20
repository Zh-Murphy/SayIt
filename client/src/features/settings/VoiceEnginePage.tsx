import {getLocale} from '@/i18n'
// 语音引擎设置页面 — 工作模式 + ASR 识别服务配置 + 识别测试

import { useEffect, useState } from 'react'
import { ChevronDown } from 'lucide-react'
import { getSetting, setSetting } from '@/services/store'
import { switchProvider, getWorkMode, type WorkMode } from '@/services/transcription'
import { refreshRecorderSettings, reconnectProvider } from '@/services/recorder'
import { refreshModeStatus } from '@/stores/modeStatus'
import { setEngineDraftDirty } from '@/stores/engineDraft'
import LocalModeSection, { LocalModeAdvancedSection } from './LocalModeSection'
import AsrTestSection from './AsrTestSection'
import { useT } from '@/i18n/useT'
import { PageTitle } from '@/components/ui/info-tip'

export default function VoiceEnginePage() {
  const t = useT()
  const [workMode, setWorkMode] = useState<WorkMode>(getWorkMode)
  // 本地模式的次级设置默认收起。原来这 4 张卡与"选模型"完全等权地平铺在一起，
  // 本地模式一屏 7 个同级标题、27 个控件，用户没法判断哪几个是必须做的。
  const [advancedOpen, setAdvancedOpen] = useState(false)

  return (
    <div className="mx-auto max-w-4xl">
      <PageTitle title={t('nav.voiceEngine')} info="本机识别 · Local ASR" />

      <div className="space-y-6">

        {/* id 供「工作模式」右上角的「待配置」徽标点击后滚动定位 */}
        <div id="engine-config" className="space-y-6">
          {workMode === 'local' && <><p className="text-xs text-muted-foreground">{getLocale()==='en'?'SenseVoice is included. Downloading another model connects to the selected model host.':'已内置 SenseVoice。点击下载其他模型时才会连接所选模型源。'}</p><LocalModeSection /></>}
        </div>

        <AsrTestSection workMode={workMode} />

        {workMode === 'local' && (
          <section className="space-y-6">
            <button
              type="button"
              aria-expanded={advancedOpen}
              aria-controls="local-advanced"
              onClick={() => setAdvancedOpen(!advancedOpen)}
              className="flex w-full items-center gap-2 rounded-md px-1 py-2 text-left text-sm text-muted-foreground transition-colors hover:text-foreground"
            >
              <ChevronDown
                className={`h-4 w-4 shrink-0 transition-transform ${advancedOpen ? 'rotate-180' : ''}`}
                aria-hidden
              />
              <span className="font-medium">{t('voiceEngine.advanced')}</span>
              <span className="text-xs">{t('voiceEngine.advancedDesc')}</span>
              <span className="h-px flex-1 bg-border" aria-hidden />
            </button>

            {advancedOpen && (
              <div id="local-advanced" className="space-y-6">
                <LocalModeAdvancedSection />
              </div>
            )}
          </section>
        )}
      </div>
    </div>
  )
}
