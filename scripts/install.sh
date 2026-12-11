#!/bin/bash
# One-time setup: installs the speech engine, downloads and verifies the speech models, then builds Echo.
# Nothing here needs admin rights or sends any of your data anywhere.
set -euo pipefail
cd "$(dirname "$0")/.."

MODELS="$HOME/Library/Application Support/Echo/models"

# name | download URL | SHA-256 published by the model's maintainers
FILES=(
  "ggml-large-v3-turbo-q5_0.bin|https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin|394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2"
  "ggml-silero-v5.1.2.bin|https://huggingface.co/ggml-org/whisper-vad/resolve/main/ggml-silero-v5.1.2.bin|29940d98d42b91fbd05ce489f3ecf7c72f0a42f027e4875919a28fb4c04ea2cf"
)

step() { printf '\n==> %s\n' "$1"; }

step "Checking requirements"
[[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ]] || { echo "Echo needs macOS 14 (Sonoma) or later."; exit 1; }
xcode-select -p >/dev/null 2>&1 || { echo "Install Apple's command line tools first: xcode-select --install"; exit 1; }
command -v brew >/dev/null || { echo "Install Homebrew first: https://brew.sh"; exit 1; }

step "Installing the speech engine (whisper.cpp)"
brew list whisper-cpp >/dev/null 2>&1 || brew install whisper-cpp

step "Downloading speech models (about 575 MB, once)"
mkdir -p "$MODELS" && chmod 700 "$MODELS"
for entry in "${FILES[@]}"; do
  IFS='|' read -r name url sha <<<"$entry"
  target="$MODELS/$name"
  if [[ -f "$target" ]] && echo "$sha  $target" | shasum -a 256 -c --status; then
    echo "$name: already installed"
    continue
  fi
  curl --fail --location --proto '=https' --tlsv1.2 --progress-bar -o "$target.part" "$url"
  if ! echo "$sha  $target.part" | shasum -a 256 -c --status; then
    rm -f "$target.part"
    echo "$name failed its checksum, so it was deleted. Please try again."; exit 1
  fi
  mv "$target.part" "$target"
  echo "$name: verified"
done

step "Building Echo"
scripts/build.sh --install

step "Done"
echo "Echo is in your menu bar. Open it from ~/Applications/Echo.app in future."
echo "The first recording asks for microphone, screen and system audio, and calendar access."
open "$HOME/Applications/Echo.app"
