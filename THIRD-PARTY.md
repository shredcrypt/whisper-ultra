# Third-party code and models

## Code in this repository

**FluidAudio** (`Vendor/FluidAudio`), Copyright FluidInference, Apache License 2.0, full text in `Vendor/FluidAudio/LICENSE`.
Taken from https://github.com/FluidInference/FluidAudio at commit 7e73ea3 and changed: trimmed to what speech recognition needs, `Sources/FluidAudio/Bridge` and `ASR/Cohere/CohereHints.swift` added, and the Cohere decoder in `ASR/Cohere` extended (listening for listed names, a confidence for every piece, stopping early, stopping endless repeats).

**fastcluster** (`Vendor/FluidAudio/Sources/FastClusterWrapper/fastcluster_internal.hpp`), BSD 2-Clause License:

Copyright until package version 1.1.23: © 2011 Daniel Müllner <https://danifold.net>. All changes from version 1.1.24 on: © Google Inc. <https://www.google.com>.
Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

## Speech models

Not part of this repository. The app downloads the one you choose from Hugging Face on first start.

| Model | Made by | Core ML version | Licence |
|---|---|---|---|
| Cohere Transcribe 2.0 Nano (default) | Cohere Labs | FluidInference/cohere-transcribe-2.0-nano-coreml | Apache-2.0 |
| Parakeet Unified EN 0.6B | NVIDIA | FluidInference/parakeet-unified-en-0.6b-coreml | CC-BY-4.0 |
| Parakeet TDT 0.6B v3 | NVIDIA | FluidInference/parakeet-tdt-0.6b-v3-coreml | CC-BY-4.0 |

Whisper Ultra is an independent project. It is not made by or connected with OpenAI (and doesn't use their Whisper model), Cohere, NVIDIA, FluidInference, Wispr Flow, Handy or T3 Code.
