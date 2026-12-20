import { getLocale } from '@/i18n'

export const RELEASE_HIGHLIGHTS = {
  version: '11.0.0',
  get items() {
    return getLocale().startsWith('zh')
      ? ['无文字光标时也可向停录窗口粘贴', '内置 SenseVoice Small，可离线听写', '停录时确定输入位置，支持选区替换与补粘贴']
      : ['Paste into the stop window even without a visible caret', 'Offline dictation with SenseVoice Small', 'Choose the destination on stop, replace selections or paste later']
  },
}
