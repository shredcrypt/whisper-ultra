# Third-party code and models

## Code in this repository

**FluidAudio** (`Vendor/FluidAudio`), Copyright FluidInference, Apache License 2.0, full text in `Vendor/FluidAudio/LICENSE`.
Taken from https://github.com/FluidInference/FluidAudio at commit 7e73ea3 and changed: trimmed to what speech recognition needs, `Sources/FluidAudio/Bridge` and `ASR/Cohere/CohereHints.swift` and `ASR/Cohere/CohereCompanion.swift` added, and the Cohere decoder in `ASR/Cohere` extended (listening for listed names, a confidence for every piece, stopping early, stopping endless repeats, reading several versions of a sound together).

**OpenCC** (`Sources/WhisperUltraKit/ChineseWords.swift`), Copyright Carbo Kuo and contributors, Apache License 2.0 (the same text as in `Vendor/FluidAudio/LICENSE`).
The dictionaries STPhrases, STCharacters and TWVariants from https://github.com/BYVoid/OpenCC at commit 12286fd, changed with `scripts/make-characters.py`: only the first reading of every word, in the forms used in Taiwan. How common a word is comes from the word counts in https://github.com/fxsjy/jieba (`jieba/dict.txt`), The MIT License (MIT), Copyright (c) 2013 Sun Junyi:

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

**fastcluster** (`Vendor/FluidAudio/Sources/FastClusterWrapper/fastcluster_internal.hpp`), BSD 2-Clause License:

Copyright until package version 1.1.23: © 2011 Daniel Müllner <https://danifold.net>. All changes from version 1.1.24 on: © Google Inc. <https://www.google.com>.
Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

## Words

The list of English words is `/usr/share/dict/web2` of macOS (Webster's Second International of 1934, copyright lapsed). The Mac app reads it there; the iPhone keyboard gets a copy when it is built.

## Models

**Tidy** (`Resources/Tidy.model`), the small model that marks repeats, restarts and lists. It is part of this repository and of the apps. Made from ELECTRA-small (https://huggingface.co/google/electra-small-discriminator, Google, Apache License 2.0, the same text as in `Vendor/FluidAudio/LICENSE`): trained further to mark words, numbers stored in 8 bits. Learned from, all changed (slips and lists put in, words marked):

- AMI Meeting Corpus, University of Edinburgh and the AMI consortium, https://groups.inf.ed.ac.uk/ami/corpus/, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
- Disfl-QA, Google Research, https://github.com/google-research-datasets/Disfl-QA, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
- SODA, Allen Institute for AI, https://huggingface.co/datasets/allenai/soda, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
- OpenAssistant Conversations (OASST1), OpenAssistant contributors, https://huggingface.co/datasets/OpenAssistant/oasst1, Apache License 2.0

The other models are not part of this repository. The app downloads the speech model you choose, and the two small models that tell voices apart, from Hugging Face. The one for loud places comes from this repository's releases.

| Model | Made by | Core ML version | Licence |
|---|---|---|---|
| Cohere Transcribe 2.0 Nano (default) | Cohere Labs | FluidInference/cohere-transcribe-2.0-nano-coreml | Apache-2.0 |
| Parakeet Unified EN 0.6B | NVIDIA | FluidInference/parakeet-unified-en-0.6b-coreml | CC-BY-4.0 |
| Parakeet TDT 0.6B v3 | NVIDIA | FluidInference/parakeet-tdt-0.6b-v3-coreml | CC-BY-4.0 |
| pyannote segmentation 3.0 (who speaks when) | pyannote, Copyright (c) 2023 CNRS | FluidInference/speaker-diarization-coreml | MIT |
| WeSpeaker v2 (what a voice sounds like) | WeSpeaker, pyannote | FluidInference/speaker-diarization-coreml | CC-BY-4.0 |

The Core ML versions are conversions of the originals by Fluid Inference. The app uses them unchanged.

**The filter for loud places** (`voice-filter-1` in the releases) is VoxLock by Arbaz Siddiqui (https://github.com/arbazsiddiqui/voxlock, Apache-2.0), changed: trained further on songs, whispers and simulated laptop microphones, and converted to Core ML. Its part that recognises a speaker is the ECAPA-TDNN model VoxLock comes with. Trained with:

| Recordings | Made by | Licence |
|---|---|---|
| LibriSpeech (speech, partly turned into whispers) | Vassil Panayotov, Guoguo Chen, Daniel Povey, Sanjeev Khudanpur | CC-BY-4.0 |
| FMA-CC-BY-Text-to-Music (songs from the Free Music Archive, only CC-BY ones) | the artists named in the dataset, collected by Lucasgitguy-co | CC-BY-4.0 |
| singing-voice-1k (singing) | LAION | CC-BY-4.0 |

No recording of a user is in it.

Whisper Ultra is an independent project. It is not made by or connected with OpenAI (and doesn't use their Whisper model), Cohere, NVIDIA, FluidInference, Wispr Flow, Handy or T3 Code.
