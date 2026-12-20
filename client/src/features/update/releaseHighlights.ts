import { getLocale } from '@/i18n'

export const RELEASE_HIGHLIGHTS = {
  version: '13.0.0',
  get items() {
    return getLocale().startsWith('zh')
      ? ['在「设置 → iPhone 联动」配对手机', '词库和文字记录自动同步', '无文字光标时也可向停录窗口粘贴', '内置 SenseVoice Small，可离线听写', '停录时确定输入位置，支持选区替换与补粘贴']
      : ['Pair your iPhone in Settings → iPhone Link', 'Sync history and vocabulary', 'Paste into the stop window even without a visible caret', 'Offline dictation with SenseVoice Small', 'Choose the destination on stop, replace selections or paste later']
  },
}
