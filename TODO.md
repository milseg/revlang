# TODO

- [ ] Add support for piping text directly via stdin.
- [ ] Add a file size check or automatically chunk larger files, possibly processing chunks concurrently.
- [ ] Add broader locale support and standardize the language parameter, keeping the current shortcuts where they do not conflict with standard locale codes.
- [ ] Buffer stderr and surface it only when llama fails.
- [ ] Tune llama completion flags for faster prefill or lower CPU/RAM use.
- [ ] Replace `/dev/stdin` with a temporary file for Windows and cross-OS support.
- [X] Add Linux install and uninstall scripts.
