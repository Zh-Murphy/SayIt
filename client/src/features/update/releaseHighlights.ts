import { getLocale } from '@/i18n'

export const RELEASE_HIGHLIGHTS = {
  version: '10.0.0',
  get items() {
    return getLocale().startsWith('zh')
      ? ['一个安装包支持 Intel 和 Apple 芯片', '内置 SenseVoice Small，可离线听写', '停录时确定输入位置，支持选区替换与补粘贴']
      : ['One app for Intel and Apple silicon', 'Offline dictation with SenseVoice Small', 'Choose the destination on stop, replace selections or paste later']
  },
}
