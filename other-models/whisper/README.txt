Whisper speech-to-text models (offline)
=======================================

These files are whisper.cpp models, NOT llama.cpp / llama-server models.
launch.sh / launch.ps1 never touch this folder.

  ggml-base.en.bin         ~148 MB   English only, small and fast (fine on CPU-only / 8 GB machines)
  ggml-large-v3-turbo.bin  ~1.6 GB   Multilingual, high quality, still reasonably fast

Get whisper.cpp (do this once while online, and keep a copy on this drive for offline use):
  - Source and releases: https://github.com/ggml-org/whisper.cpp
    Prebuilt binaries are attached to its "bNNNN" releases (e.g. whisper-bin-x64.zip for
    Windows, whisper-bin-ubuntu-x64.tar.gz for Linux x86_64).
  - macOS: brew install whisper-cpp
  - Arch Linux / Omarchy: sudo pacman -S whisper-cpp
  - Or build from source: cmake -B build && cmake --build build -j --config Release

Example (transcribe a 16 kHz WAV file):
  whisper-cli -m ggml-large-v3-turbo.bin -f recording.wav            # prints the transcript
  whisper-cli -m ggml-base.en.bin -f recording.wav -otxt             # writes recording.wav.txt
  Convert other audio first: ffmpeg -i input.m4a -ar 16000 -ac 1 recording.wav

whisper.cpp also includes "whisper-server" (offline HTTP API):
  whisper-server -m ggml-large-v3-turbo.bin --host 127.0.0.1 --port 8081

Source: https://huggingface.co/ggerganov/whisper.cpp  (sizes + sha256 are in models-manifest.json;
check them offline with ./verify-models.sh --sha from the drive root).
