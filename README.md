# Revlang

A local, offline AI writing reviewer for the command line. Revlang runs a quantized Qwen2.5-3B-Instruct model through llama.cpp, returns a short C1-level review and a score, and never sends your text to a remote service. It supports plain-text files (Markdown, `.txt`, and similar) and three English varieties: British (`en`), American (`us`), and neutral business English (`n`, the default).

## Quickstart

### Install

From the repository root:

```bash
./scripts/install.sh
```

The installer:

1. installs the `llama` binary via [llama.app](https://llama.app);
2. downloads the Qwen2.5-3B-Instruct Q4_K_M model to `~/.local/share/revlang/model.gguf`;
3. builds `revlang` and installs it to `~/.local/bin/revlang`.

Ensure `~/.local/bin` is on your `PATH`; the installer warns you if it is not. Re-running is safe, and `--force` re-downloads the model and rebuilds the binary. Run `./scripts/install.sh --help` for all options.

To uninstall:

```bash
./scripts/uninstall.sh
```

This removes the global binary, the local build artifact, and the model. The shared `llama` binary is kept by default; add `--llama` to remove it as well. Use `--dry-run` to preview removals.

### Run

```bash
revlang <filename> [var]
```

- `<filename>`: path to a plain-text file.
- `[var]`: `en` (British English), `us` (American English), or `n` (neutral business English). Defaults to `n`.

The review is printed to stdout as three short sections: what was done well, the flaws with concrete fixes, and a score from 1 to 10 followed by a status emoji (✅ 8–10, ⚠️ 5–7, ❌ 1–4).

```bash
revlang draft.md
revlang draft.md us
```

Set `REVLANG_MODEL` to use a different GGUF file:

```bash
REVLANG_MODEL=/path/to/model.gguf revlang draft.md
```

### Examples

The examples below are illustrative and use the default variety (`n`).

**Low quality**

Input:

```text
me and my friend was go to the store yesterday and we buyed some stuffs it was good
```

Output:

```text
What was done well:
- The message is understandable.

Flaws:
- "me and my friend" → "my friend and I".
- "was go" → "went"; "buyed" → "bought".
- "some stuffs" → "some stuff".
- "it was good" is vague; state what was good.

The final score: 3/10 ❌
```

**Medium quality**

Input:

```text
Our team has completed the project ahead of schedule. We think the results are good and want to share them with you soon.
```

Output:

```text
What was done well:
- Clear purpose and logical order.

Flaws:
- "We think the results are good" is vague; name the outcome.
- "soon" is imprecise; give a date.
- Remove "We think" to sound more confident.

The final score: 6/10 ⚠️
```

**High quality**

Input:

```text
The migration finished two days early, with no downtime and no data loss. We will share the full report on Friday.
```

Output:

```text
What was done well:
- Concise, specific, and appropriate for business communication.

Flaws:
- No material issues found.

The final score: 9/10 ✅
```

## Local development

### Prerequisites

- Go 1.27 or newer (see `go.mod`).
- `llama` from llama.cpp, available on `PATH`.
- The Qwen2.5-3B-Instruct Q4_K_M model at `~/.local/share/revlang/model.gguf` (or set `REVLANG_MODEL`).
- `curl` and standard coreutils.

The recommended way to prepare these is `./scripts/install.sh`. To set them up manually:

```bash
# Install llama.cpp (macOS/Linux)
curl -LsSf https://llama.app/install.sh | sh

# Create the model directory
mkdir -p ~/.local/share/revlang

# Download the Qwen2.5-3B-Instruct GGUF model
curl -L -o ~/.local/share/revlang/model.gguf \
  "https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf"
```

### Build & run

```bash
# Run directly from the repository
go run . sample.txt

# Build and run the binary
go build -o revlang .
./revlang sample.txt
```

## Hardware Requirements

Measurements were taken with `/usr/bin/time -v` on an i7-13620H, 16 GB RAM, Linux x86_64, using `llama` 1.1.0-dev with 6 threads. The input was `sample.txt`:

```text
This is a very simple test text that basically needs some review.
```

Command:

```bash
/usr/bin/time -v ./revlang sample.txt
```

| Component | Peak RAM | CPU | Storage |
|---|---|---|---|
| `revlang` binary | < 10 MB | negligible | 2.9 MB |
| `llama.cpp` runtime (`llama`) | ~2.4 GiB end-to-end (model included) | 2.3–4.3 s wall; ~2.4–4.1 s CPU | 570 MB |
| Qwen2.5-3B-Instruct Q4_K_M | included above | — | 2.0 GiB |

Recommended minimum: **4 GB RAM, 2 CPU cores, and about 5 GB of free disk** (the extra space covers model updates). For smoother results, use **8 GB RAM and 4 or more cores**.

### Model storage

| Model | Quantization | Size |
|---|---|---|
| Qwen2.5-3B-Instruct | Q4_K_M | 2.0 GiB (2,104,932,768 bytes) |

## Limitations

The runtime context window is capped at 4096 tokens (`-c 4096` in `main.go`). This budget covers the prompt, the submitted text, and the model's reply, so a single run can safely review roughly 3,000–3,500 words of prose (about 15 pages). That is sufficient for most articles, essays, and documentation, but longer files should be split before review.

The runtime is tuned for domestic CPU performance and low RAM consumption, prioritizing accessibility over throughput.

Revlang is an early-stage project. Use it with caution and verify important edits closely.

- It accepts plain-text files only; PDF, DOCX, and similar formats are not supported.
- The model may occasionally ignore the requested output format or assign inconsistent scores.
- Only English varieties are supported.

### Supported platforms

Linux is officially supported and tested. macOS should work with the manual setup above but has not been tested. Windows is not supported because the runtime reads the prompt from `/dev/stdin`.

## Next steps

- Add support for piping text directly via stdin.
- Add a file size check or automatically chunk larger files, possibly processing chunks concurrently.
- Add broader locale support and standardize the language parameter, keeping the current shortcuts where they do not conflict with standard locale codes.
- Buffer stderr and surface it only when llama fails.
- Tune llama completion flags for faster prefill or lower CPU/RAM use.
- Replace `/dev/stdin` with a temporary file for Windows and cross-OS support.

See [TODO.md](TODO.md) for the current task list.

## Resources

- [llama.cpp](https://github.com/ggml-org/llama.cpp) — inference runtime.
- [llama.app](https://llama.app) — installer used by the project.
- [Qwen2.5-3B-Instruct-GGUF](https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF) — model repository.
- [`scripts/install.sh`](scripts/install.sh) and [`scripts/uninstall.sh`](scripts/uninstall.sh) — installation scripts.

## License

This repository is available as open-source under the [MIT License](LICENSE).
