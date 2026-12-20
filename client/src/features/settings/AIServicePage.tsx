import {getLocale} from '@/i18n'
// AI 服务配置页面

import AIProviderSection from './AIProviderSection'
import { useT } from '@/i18n/useT'
import { PageTitle } from '@/components/ui/info-tip'

export default function AIServicePage() {
  const t = useT()
  return (
    <div className="mx-auto max-w-4xl">
      <PageTitle title={t('nav.aiService')} info={t('aiService.subtitle')} />
      <div className="space-y-6">
        <p className="mb-4 text-sm text-muted-foreground">{getLocale()==='en'?'Only local inference at 127.0.0.1. Use a trusted offline service, never a gateway to a cloud model.':'仅支持本机 Ollama 或兼容接口。请使用离线模型，勿接入转发到云端的代理。'}</p><AIProviderSection />
      </div>
    </div>
  )
}
