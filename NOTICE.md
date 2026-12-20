# SayIt Local

Maintainer of the macOS community edition · Murphy<br>
Source and release history · https://github.com/Zh-Murphy/SayIt<br>
Upstream · Liu Qianglong and Claude · https://github.com/crosswk/SayIt/tree/905125dff08545f5147a3fdab92ee5226905bfc7<br>
Application license · GNU AGPL v3, see LICENSE. Original notices remain in effect.

Murphy's modifications include Intel and Apple silicon packaging, local-only processing, dictation destination checks, learning from local corrections and imports, context dictionaries, voice snippets and paste controls. See README.md for details.

## Model downloaded at build time

SenseVoiceSmall-Q8_0.gguf · SenseVoice Small by FunAudioLLM / Alibaba Group<br>
Original model · https://huggingface.co/FunAudioLLM/SenseVoiceSmall<br>
GGUF distribution · https://huggingface.co/cswk/sayit-asr-gguf<br>
Model license · https://github.com/modelscope/FunASR/blob/main/MODEL_LICENSE<br>
The separate FunASR model license is reproduced in licenses/FunASR-MODEL_LICENSE.txt.

## iPhone keyboard archive · 2026-12-21

Modified by Murphy. This branch includes Shengjian 1.4.2 for iPhone, a keyboard extension and the corresponding Mac pairing changes. The application is distributed under the [GNU AGPL v3](LICENSE). The following components retain their own notices and terms.

- [transcribe.cpp](ios/App/Transcribe-LICENSE.txt) · MIT. See the [vendored code](client/src-tauri/vendor/transcribe-cpp-sys).
- [librime](https://github.com/rime/librime) · [BSD 3-Clause](ios/Keyboard/Rime-LICENSE.txt). See also the [static package notices](ios/Keyboard/Rime-Notices.txt).
- [Rime Ice](https://github.com/iDvel/rime-ice/tree/a324536f15d62f0f46315c4ee93f58d01d294342) · [GPL v3](ios/Keyboard/Ice-LICENSE.txt). The build prepares the full Pinyin scheme from the pinned distribution.
- [OpenCC 1.1.9](https://github.com/BYVoid/OpenCC/blob/ver.1.1.9/LICENSE) · the dictionary build copies the upstream license alongside the generated resources.
- Optional [Fun-ASR Nano](https://huggingface.co/FunAudioLLM/Fun-ASR-Nano-2512) weights are supplied separately. Check the terms of the model distribution before use or redistribution.

This source archive does not distribute the downloaded models, compiled dictionaries or static Rime binary. See [build-ice.sh](ios/build-ice.sh), [prepare-rime.sh](ios/prepare-rime.sh) and [prepare-model.zsh](prepare-model.zsh) for the sources and checksums.
