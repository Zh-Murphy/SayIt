import { startWebviewKeyboardFallback } from './services/webviewKeyboardFallback'
import {startPhone} from './services/phone'
import React from 'react'
import {startEditLearning} from './services/editLearning'
import {startLearning} from './services/learning'
import ReactDOM from 'react-dom/client'
import { HashRouter } from 'react-router-dom'
import App from './App'
import './index.css'
import { addRuntimeEvent } from './services/debugLog'

import { initProviderFromStore } from './services/transcription'
import { initLanguage, initLocaleDefaults } from './stores/language'

import { IS_MAC } from './lib/platform'
import { installMacWebviewBehavior } from './lib/macWebview'

// mac：系统滚动条、界面文字不可选、右键菜单只留在输入框里（见 lib/macWebview.ts）。
// 放在最前面，首帧就带上 platform-mac。
if (IS_MAC) installMacWebviewBehavior()

async function bootstrap() {
  const language = await initLanguage()
  await initLocaleDefaults(language)
  await initProviderFromStore()
  startLearning()
  void startPhone().catch(()=>{})
  void startEditLearning()
  void startWebviewKeyboardFallback()
  ReactDOM.createRoot(document.getElementById('root')!).render(
    <HashRouter>
      <App />
    </HashRouter>,
  )
}

void bootstrap()
