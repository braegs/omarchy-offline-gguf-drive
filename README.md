# Omarchy Offline GGUF Drive

A portable external USB drive with local AI models (`.gguf`), bundled `llama.cpp` runtimes for every common OS, and a hardware-aware launcher. **No internet is needed on the target computer.** The drive can also hold a bootable, offline [Omarchy](https://omarchy.org) Linux install.

Maintained by **Joshua Smith** · GitHub [@braegs](https://github.com/braegs) · X [@WILAFmedia](https://x.com/WILAFmedia). Follow on X for updates.

## Intended use

This kit turns **one external USB drive into an AI model and runtime drive that works with no internet at all**:

- **Plug in and run on macOS, Windows, or Linux.** It doesn't need internet, cloud accounts, or installers, and it leaves the host operating system alone. Every program and model runs straight from the drive.
- **Picks the model for the machine.** The launcher reads the host's RAM and GPU memory (VRAM). It then starts the largest `.gguf` model that fits, using the bundled `llama.cpp` server. The server listens on `127.0.0.1` only and runs with `--offline`.
- **Optional bootable Linux.** A separate partition can hold an x86_64 [Omarchy](https://omarchy.org) install for PCs and Intel Macs. It is built from the official offline ISO and never touches the models partition.
- **Made for** cut-off computers, travel, field work, privacy-sensitive work, and keeping an offline backup of capable local models.

It is **not** a hosted service and does not phone home. Model files are not stored in this repo. The scripts download them from Hugging Face on a connected prep machine, check them against `models-manifest.json`, and from then on everything runs offline.

> **Repository policy:** this repo is maintained by its owner and is effectively read-only for the public. Model suggestions are welcome through the process below. Pull requests and code changes from others are not accepted.

## Get the kit and build your own offline drive

**Anyone can download this repo:** run `git clone https://github.com/braegs/omarchy-offline-gguf-drive.git`, or click GitHub's **Code → Download ZIP** button.

> **What GitHub hosts:** only the lightweight **setup kit**, which is well under 1 MB of launchers, the model manifest, downloader/verifier scripts, and Omarchy integration files.
> It does **not** include the `.gguf` models (~23 GB for the core set, ~40 GB with the 32B coder, ~85 GB with every heavy model), the `llama.cpp` binaries (~700 MB unpacked), or the 6.4 GB Omarchy ISO. GitHub doesn't host multi-gigabyte binary files in a repository, so you download those yourself in one step from their official public sources.

### Build steps
1. **Prepare a USB drive.** Format it as **exFAT** (a GPT partition named `GGUF` is recommended), so macOS, Windows, and Linux can all read and write it. For the optional bootable Omarchy partition, leave ~120 GB unallocated or as a separate placeholder partition (see *Omarchy* below).
2. **Copy the setup kit to the root of the drive.** Clone it there, or extract the ZIP's contents so that `launch.sh`, `models-manifest.json`, etc. sit at the top level of the drive.
3. **One-time online setup:** while connected to the internet, run these from the drive (macOS/Linux terminal; on Windows use Git Bash or WSL). They need `bash`, `curl`, and `python3`.
   ```bash
   cd /Volumes/GGUF                 # or wherever the drive is mounted
   ./download-runtimes.sh           # llama.cpp prebuilt binaries (official ggml-org/llama.cpp release) -> runtimes/
   ./download-models.sh             # core .gguf models (tiers 1-2 + embeddings) from Hugging Face -> models/
   ./download-models.sh --extra --vision --whisper   # optional: Gemma-3-12B, Qwen2.5-VL-7B vision (+mmproj), Whisper speech models
   ./download-heavy-models.sh       # optional: Qwen2.5-Coder-32B (~19.9 GB), Qwen3-30B-A3B (~18.6 GB), Llama-3.3-70B (~42.5 GB), Qwen4-35B-A3B abliterated (~35.2 GB, 2 shards)
   ./download-omarchy-iso.sh        # optional: official Omarchy x86_64 ISO (~6.4 GB) + sha256 -> omarchy/iso/
   ./verify-models.sh               # checks GGUF header + size of every model (add --sha for full SHA-256)
   ```
   If you get `Permission denied`, run `chmod +x *.sh omarchy/*.sh` once, or start each script with `bash`, e.g. `bash download-models.sh`. ZIP downloads don't keep the executable flag.
   Every download is saved straight to the drive (none of it lands on your computer's internal disk), and model/ISO downloads pick up where they left off if interrupted.
4. **Done. From now on the drive works 100% offline.** Plug it into any supported computer and run `launch.sh`, `launch.command`, or `launch.bat` (see *Quick start*). After the one-time setup, nothing connects to the internet.

## Drive layout (GPT)

| # | Name | Format | Size | Purpose |
|---|------|--------|------|---------|
| 1 | EFI | FAT32 | 210 MB | Standard EFI system partition |
| 2 | **GGUF** | exFAT | most of the drive (e.g. 880 GB on a 1 TB drive) | Models, runtimes, launchers. Reads and writes on macOS, Windows, and Linux |
| 3 | **OMARCHY** | exFAT (placeholder) | ~120 GB | Space set aside for the bootable Omarchy install |

```
GGUF/
├── launch.sh / launch.command    macOS + Linux launcher (launch.command = Finder double-click)
├── launch.ps1 / launch.bat       Windows launcher (launch.bat = double-click)
├── models/
│   ├── tier1-4to8gb/             Qwen3-0.6B Q8_0, Qwen3-1.7B Q4_K_M, Qwen3-4B Q4_K_M
│   ├── tier2-8to16gb/            Qwen3-8B, Qwen2.5-Coder-7B-Instruct, Qwen3-14B, Gemma-3-12B-it (Q4_K_M)
│   ├── tier3-32gb-plus/          Qwen2.5-Coder-32B-Instruct, Qwen3-30B-A3B (MoE), Llama-3.3-70B-Instruct (Q4_K_M), Qwen4-35B-A3B abliterated (UD-Q4_K_M, 2 shards)
│   ├── embeddings/               nomic-embed-text-v1.5 Q8_0
│   └── vision/
│       └── Qwen2.5-VL-7B-Instruct/   Q4_K_M model + mmproj (Q8_0) projector, used only with --vision
├── other-models/
│   └── whisper/                  whisper.cpp speech-to-text: ggml-base.en, ggml-large-v3-turbo (see README.txt)
├── runtimes/                     llama.cpp b13171 prebuilt binaries
│   ├── macos-arm64  macos-x64  linux-x64  linux-x64-vulkan  windows-x64  windows-x64-vulkan
├── omarchy/                      Omarchy boot and auto-start kit, plus iso/omarchy-4.6.1-x86.iso
├── models-manifest.json          URLs, sizes, and sha256 for every model
├── download-models.sh            Top up models (internet needed on the prep machine only)
├── download-heavy-models.sh      Tier 3: Qwen2.5-Coder-32B, Qwen3-30B-A3B, Llama-3.3-70B, Qwen4-35B-A3B abliterated
├── download-runtimes.sh          Get the llama.cpp prebuilt binaries into runtimes/
├── download-omarchy-iso.sh       Get the latest official Omarchy ISO
└── verify-models.sh              Offline integrity check (GGUF magic, size, and optional --sha; includes whisper files)
```

## Quick start (offline)

Once the server starts, open **http://127.0.0.1:8080**. That page is llama.cpp's built-in chat UI. It also serves an OpenAI-compatible API at `/v1`. The server listens on localhost only and runs with `--offline`.

**macOS (Apple Silicon or Intel):** double-click `launch.command`, or run:
```bash
/Volumes/GGUF/launch.sh            # best general model for this Mac
/Volumes/GGUF/launch.sh --code     # prefer the coder model
/Volumes/GGUF/launch.sh --list     # show which models fit this machine
/Volumes/GGUF/launch.sh --vision   # vision model + mmproj: attach images in the web UI
```

**Windows 10/11 x64:** double-click `launch.bat`, or run `powershell -ExecutionPolicy Bypass -File E:\launch.ps1 -Code`.
The launcher uses the Vulkan build when it finds an NVIDIA or AMD GPU (2 GB VRAM or more) with a Vulkan driver. Otherwise it uses the CPU build.

**Linux x86_64 (incl. Omarchy):** mount the drive, then run `bash /path/to/GGUF/launch.sh`. Add `--bg` to keep the server running in the background after the terminal closes (`--status` and `--stop` manage it).
If the exFAT mount does not allow running programs, the launcher copies the runtime (~100 MB) to `~/.cache/gguf-drive/` once and runs it from there.

### How the model is chosen
- The launcher reads total RAM (and VRAM from `nvidia-smi`, `rocm-smi`, or sysfs; Apple Silicon uses unified memory).
- Usable budget: 60% of RAM on machines with 8 GB or less, 70% up to 24 GB, and 75% above that. With a GPU, 90% of VRAM also counts.
- A model fits when its file size plus 10% plus 1 GB for context is within the budget. The launcher picks the largest fitting model. General models come first; `--code` puts coder models first.
- Rough results: **8 GB** → Qwen3-4B · **16 GB** → Qwen3-14B · **32 GB** → Qwen3-30B-A3B (general) or Qwen2.5-Coder-32B (with `--code`) · **64 GB** → Llama-3.3-70B, if you downloaded it.
- **Never auto-picked as chat models:** `models/embeddings/` (use `--embed`), `models/vision/` and any `mmproj*.gguf` projector (use `--vision`), and anything outside `models/` (e.g. `other-models/whisper/`).
- **Vision:** `--vision` picks the largest `models/vision/<name>/` folder that fits and runs it as `-m <model> --mmproj <mmproj file>`. `--vision Qwen2.5-VL` picks a folder by name, and `--model Qwen2.5-VL` also adds the matching mmproj automatically. Windows: `-Vision` / `-VisionName`. To add another vision model, make a new `models/vision/<name>/` folder holding the model `.gguf` plus its `mmproj*.gguf`.
- **Split (sharded) models:** Qwen4-35B-A3B abliterated comes as two files, `...-00001-of-00002.gguf` (the model) and `...-00002-of-00002.gguf` (a required companion table). Keep both in the same folder. The launcher treats shard 00001 as the model, counts both shards toward its size, never picks shard 00002 by itself, and llama.cpp loads shard 00002 automatically. Start it by name with `--model Qwen4` (`-Model Qwen4` on Windows). It needs a machine with about 36 GB of RAM/VRAM, and the bundled llama.cpp b13171 supports the Qwen4 architecture.
- **Speech-to-text:** the Whisper files in `other-models/whisper/` run with [whisper.cpp](https://github.com/ggml-org/whisper.cpp) (`whisper-cli` / `whisper-server`), not with `llama-server`. See `other-models/whisper/README.txt`.
- Overrides: `--model Qwen3-1.7B`, `--ctx 8192`, `--port 8090`, `--cpu`, `--bg` / `--status` / `--stop` (background server), `--embed` (embeddings server), `--vision [name]`, and `-- <extra llama-server args>`.

## Omarchy (bootable, offline)

Facts this plan relies on, checked against omarchy.org and the omacom/omarchy-iso README in December 2026:
- The official x86_64 ISO (4.6.1, 6.4 GB) **bundles its full package mirror**, so it installs without internet. It can also **"Just try"** Omarchy live (press Space at boot).
- The installer offers a **"Free space install"** that installs into unallocated space and leaves other partitions alone. That keeps the GGUF partition safe.
- Secure Boot must be off. The disk is LUKS-encrypted, so use a wired or 2.4 GHz keyboard for the password prompt.
- Apple Silicon Macs cannot boot this drive. They use the GGUF partition from macOS.

### Build steps (one-time, on any x86_64 Linux machine)
```bash
cd /path/to/GGUF/omarchy
sudo ./build-omarchy-partition.sh flash-usb  --usb /dev/sdY      # writes the bundled ISO (sha256 checked) to a SEPARATE 8 GB+ stick
sudo ./build-omarchy-partition.sh free-space --device /dev/sdX   # deletes only the OMARCHY placeholder
```
(On a Mac, `omarchy/prepare-free-space-macos.sh` does the free-space step, and balenaEtcher can write the ISO.)

1. Boot an x86_64 PC or Intel Mac from the stick with the GGUF drive plugged in. On Intel Macs, hold **Option** at power-on. T2 Macs also need external boot allowed in Startup Security Utility.
2. Select the external drive that holds the `GGUF` partition, then **Free space install**.
3. Boot the new Omarchy from the drive, then run:
   ```bash
   sudo /mnt/gguf/omarchy/build-omarchy-partition.sh make-portable   # adds EFI/BOOT/BOOTX64.EFI so the drive boots on other PCs
   bash /mnt/gguf/omarchy/install-gguf-integration.sh               # auto-mount GGUF and auto-start llama-server
   ```
   (Before the integration is installed, mount the drive manually: `sudo mkdir -p /mnt/gguf && sudo mount -o uid=$(id -u),gid=$(id -g) LABEL=GGUF /mnt/gguf`.)

### Omarchy that is already installed (no ISO needed)

Plug in the drive. The desktop mounts it at `/run/media/$USER/GGUF` (not `/mnt/gguf`, which only exists after the integration below is installed), so run everything from that folder:

```bash
cd /run/media/$USER/GGUF            # or find it with: findmnt -S LABEL=GGUF
bash launch.sh --bg                 # starts the server in the background; open http://127.0.0.1:8080
bash launch.sh --status             # is it running?   bash launch.sh --stop   # stop it
bash omarchy/install-gguf-integration.sh --no-mount   # optional: start at login, no sudo
```

Leave out `--no-mount` to also install the `/mnt/gguf` mount unit and udev rule (uses sudo). `gguf-llama.service` (a systemd user unit) then runs `launch.sh`, which picks the model for that machine. To change the launcher flags, set `Environment=GGUF_LAUNCH_ARGS=--code` in `~/.config/systemd/user/gguf-llama.service`.

**Limits:** Omarchy installs hardware-specific packages for the machine it was installed on. It usually boots on other x86_64 hardware, but some GPUs (especially NVIDIA) may need extra drivers that are not set up for that machine. TPM auto-unlock is tied to the install machine; other machines ask for the LUKS password.

## Troubleshooting (Linux / Omarchy)

| Symptom | Cause and fix |
|---|---|
| `bash /mnt/gguf/omarchy/install-gguf-integration.sh` says *No such file* | `/mnt/gguf` only exists after the integration is installed. Run the script from where the drive is mounted now (`/run/media/$USER/GGUF/omarchy/…`, see `findmnt -S LABEL=GGUF`). `--no-mount` skips the `/mnt/gguf` part. |
| The server stops when I close the terminal | `launch.sh` runs in the foreground by default. Use `launch.sh --bg` (stop with `--stop`), or install the autostart service. |
| *Port 8080 is already in use* | Another server is running. `launch.sh --status` / `--stop`, or pick another port with `--port 8090`. To see what holds the port: `ss -ltnp 'sport = :8080'`. |
| The machine runs out of memory when I start `llama-server` by hand | Without `-c` it uses the model's full context and 4 request slots, which can add several GB of KV cache. `launch.sh` sets `-c 4096 -np 1` on 8 GB machines; if you run the binary yourself, pass the same flags. |
| Old CPU (no AVX2, e.g. a 2012-era Intel Core) | Works. The Linux runtime ships several CPU builds and picks the best one automatically, so nothing needs to be rebuilt. Qwen3-4B Q4_K_M was run successfully this way on an 8 GB Ivy Bridge machine. Replies are slower; `--model Qwen3-1.7B` or `Qwen3-0.6B` is faster. |
| I copied the runtime and model to the internal disk | Keep every `lib*.so` file next to `llama-server` (or set `LD_LIBRARY_PATH` to that folder). The launcher does this for you in `~/.cache/gguf-drive/` when the drive is mounted noexec. Use `--model /path/to/file.gguf` for a model that is not on the drive. |
| Where are the logs? | `~/.local/state/gguf-drive/server.log` (`--bg`), or `journalctl --user -u gguf-llama -f` (service). Check it is up: `curl -s http://127.0.0.1:8080/health`. |
| *no API key is set and CORS allows all origins* in the log | Expected: the server listens on `127.0.0.1` only, so only this computer can reach it. Do not change `--host` to `0.0.0.0` on a shared network. |

## Adding more models and non-GGUF resources

### Adding more `.gguf` models
Put the file in the folder for the machine size it's meant for:

| Folder | For |
|---|---|
| `models/tier1-4to8gb/` | Small models for 4–8 GB RAM / CPU-only machines |
| `models/tier2-8to16gb/` | Mid-size models for 8–16 GB RAM |
| `models/tier3-32gb-plus/` | Large models for 32 GB+ RAM or GPU workstations |
| `models/embeddings/` | Embedding models (used with `--embed`) |

**You don't need to edit any config.** Each time `launch.sh` / `launch.ps1` starts, it scans everything under `models/`. It picks a model by **file size** against the machine's RAM/VRAM, and by **file name** when you use `--code` (any name containing `coder` counts). A model you add shows up in `./launch.sh --list` right away, and you can choose it with `--model <part-of-name>`.

To keep big downloads off your laptop's internal disk, change into the folder **on the drive** and download there:

```bash
cd /Volumes/GGUF/models/tier2-8to16gb        # macOS (Linux: e.g. /mnt/gguf/models/...)
curl -L -C - -O "https://huggingface.co/<owner>/<repo>/resolve/main/<file>.gguf"
head -c 4 <file>.gguf; echo                   # should print: GGUF
```
On Windows (PowerShell): `cd E:\models\tier2-8to16gb; curl.exe -L -C - -O "<url>"`.
To have `download-models.sh` and `verify-models.sh` track a model, add it to `models-manifest.json` with its size and SHA-256.

### Adding non-GGUF models and other offline resources
Safetensors checkpoints, Whisper/voice models, image models, datasets, documentation, offline installers, and so on go in **your own top-level folders** at the root of the `GGUF` partition. For example:

```
GGUF/
├── other-models/      (safetensors, whisper, stable-diffusion, …)
├── resources/         (datasets, PDFs/docs, offline installers, …)
├── models/            ← leave as is (launcher scans this)
├── runtimes/          ← leave as is
├── omarchy/           ← leave as is
└── launch.sh / launch.ps1 / launch.bat / launch.command   ← leave as is
```

The launcher only looks in `models/` and `runtimes/`, so anything outside **`models/`, `runtimes/`, and `omarchy/`** can't affect it. The partition is exFAT, so those folders read and write normally on macOS, Windows, and Linux. Leave `models/`, `runtimes/`, `omarchy/`, and the root `launch.*` files where they are. Don't put non-GGUF files inside `models/`.

## Suggesting models for future offline drives

Have a `.gguf` model you think belongs on a future offline drive? **Suggest it in Discussions:**

👉 **[Suggest a model](https://github.com/braegs/omarchy-offline-gguf-drive/discussions/new?category=ideas)** (Discussions → *Ideas*, with a short form)

Please include:

| Field | Example |
|---|---|
| Model name | Qwen3-30B-A3B |
| Hugging Face repo and file | `unsloth/Qwen3-30B-A3B-GGUF` / `Qwen3-30B-A3B-Q4_K_M.gguf` |
| Quantization | `Q4_K_M` (or `Q8_0`, etc.) |
| Approximate size | ~18.6 GB |
| Target RAM tier | Tier 1 (4–8 GB) · Tier 2 (8–16 GB) · Tier 3 (32 GB+ / GPU) · Embeddings |
| Best at | coding, reasoning, multilingual chat, embeddings/search, vision… |
| License | Apache-2.0, Llama community license, etc. |

**How suggestions are handled:** the maintainer reviews every suggestion by hand. Before a model is added to `models-manifest.json` or to a drive, the maintainer checks its file size, its **SHA-256** against the Hugging Face LFS hash, and its **GGUF header** (the first four bytes must be `GGUF`). Then it is test-loaded with the bundled `llama.cpp`. A suggestion does not guarantee the model will be added. Please don't post download links outside Hugging Face.

## Integrity
```bash
./verify-models.sh          # magic bytes + sizes (fast)
./verify-models.sh --sha    # full sha256 against Hugging Face LFS hashes (slow)
```
Always eject the drive before unplugging. exFAT has no journal.

## Maintainer and follow

- **Joshua Smith**
- GitHub: [github.com/braegs](https://github.com/braegs)
- X: [@WILAFmedia](https://x.com/WILAFmedia). **Follow on X** for updates, new offline drive builds, and other projects.

Suggestions for models to include go through [Discussions → Ideas](https://github.com/braegs/omarchy-offline-gguf-drive/discussions/new?category=ideas).
