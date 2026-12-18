# zfg

Exploration of a Nix-like package manager written in Nushell.

Status: design notes and untested sketches. Nothing here has been run.

## Two designs

### 1. Nix clone (`sketches/nix-clone.nu`)

- A derivation is a Nushell record.
- The output path is `<store>/<sha256 of the record>-<name>`, and dependency output paths are part of the hash, so changes propagate.
- `realise` builds dependencies first, builds into a temporary directory, then moves it into the store.
- Still missing: sandboxing (`bwrap`), fixed-output fetchers, profiles and generations, reference scanning, garbage collection.

### 2. Global declarative package manager (`sketches/declarative.nu`)

No store isolation. A reconciler compares a desired-state file with installed packages and applies the difference through backends (apt, cargo, ...). A state file records which packages are managed, so removing an entry from the config uninstalls only what this tool installed.

Trade-offs compared with Nix: no rollback, no reproducibility, no atomic apply, and dependency handling is left to each backend.

Rough effort: a working tool with 3-4 backends, state tracking and a `--plan` mode is about a week of part-time work.

## Notes

- Nushell is eager, so large package sets need modules or closures loaded on demand.
- Closures cannot be hashed, so builders are strings or script files.
- Multiline builder scripts are easiest as raw strings: `r#'...'#`.
