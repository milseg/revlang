# SCRIPTS

## install.sh

1. installs the `llama` binary via [llama.app](https://llama.app);
2. downloads the Qwen2.5-3B-Instruct Q4_K_M model to `~/.local/share/revlang/model.gguf`;
3. builds `revlang` and installs it to `~/.local/bin/revlang`.

## uninstall.sh

Removes the global binary, the local build artifact, and the model. The shared `llama` binary is kept by default; add `--llama` to remove it as well. Use `--dry-run` to preview removals.
