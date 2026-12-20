import { Card, CardContent } from '@/components/ui/card'
import { RELEASE_HIGHLIGHTS } from '@/features/update/releaseHighlights'
import appIcon from '@/assets/icon-128.png'
import { getLocale, t } from '@/i18n'
import { useT } from '@/i18n/useT'

const currentVersion = __APP_VERSION__
export default function About(){
  const t=useT()
  return (
    <div className="mx-auto max-w-4xl">
      <h1 className="mb-4 text-2xl font-bold">{t('about.title')}</h1>

      <Card>
        <CardContent className="p-6">
          {/* 品牌 */}
          <div className="flex items-center gap-4">
            <img src={appIcon} alt="SayIt" className="h-16 w-16 rounded-2xl" />
            <div>
              <h2 className="text-2xl font-bold tracking-tight" style={{ fontFamily: "'Nunito', sans-serif", fontWeight: 800 }}>
                SayIt Local
              </h2>
              <p className="text-sm text-muted-foreground">{t('about.tagline')}</p>
          <p className="mt-4 text-sm text-muted-foreground">v10 ({currentVersion}) · Murphy · AGPL-3.0</p>
          <p className="mt-2 text-sm text-muted-foreground">github.com/Zh-Murphy/SayIt<br />Upstream · crosswk/SayIt 0.2.7 · Liu Qianglong &amp; Claude</p>
          </div></div>

          {/* 本次更新 */}
          {RELEASE_HIGHLIGHTS.version === currentVersion && RELEASE_HIGHLIGHTS.items.length > 0 && (
            <div className="mt-6">
              <h3 className="mb-3 text-sm font-medium">{t('about.releaseNotes', { version: RELEASE_HIGHLIGHTS.version })}</h3>
              <ul className="space-y-1.5">
                {RELEASE_HIGHLIGHTS.items.map((item, index) => (
                  <li key={index} className="flex gap-2 text-sm text-muted-foreground">
                    <span className="mt-2 h-1 w-1 shrink-0 rounded-full bg-muted-foreground/50" />
                    <span>{item}</span>
                  </li>
                ))}
              </ul>
            </div>
          )}
        </CardContent>
      </Card>
    </div>
  )
}
