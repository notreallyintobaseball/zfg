# zfg

A small declarative package installer written in Nushell. A package is a data
file (a *recipe*) with named *flavors*, such as "install from dnf" or "build
from source". zfg turns a recipe into a plan, then runs it.

Tested with Nushell 0.117.0. The kitty recipe is only exercised as a dry run
here, and its Fedora package names and build flags are from memory and
unverified. The `hello` recipes build and install for real in the demo.

## Quick start

```nu
nu demo.nu                                   # scripted end-to-end demo
nu zfg.nu list-recipes
nu zfg.nu plan kitty                         # default flavor (dnf)
nu zfg.nu plan kitty -f source --extra-flags "--debug"
nu zfg.nu install hello --home /tmp/zfg-home # real install into a sandbox dir
nu zfg.nu installed --home /tmp/zfg-home
```

`--home` redirects config files, the build cache and the state file, which makes
it safe to try things. Without it, zfg uses your real home directory.

## Layout

```
zfg.nu            CLI: list-recipes, show, plan, install, installed
lib/recipe.nu     registry resolution, recipe lookup and validation
lib/plan.nu       recipe + options -> ordered list of actions (pure)
lib/run.nu        show or execute actions, state file
registry.nuon     where recipes come from (local dirs and/or git repos)
recipes/          kitty.nuon (dnf + source flavors), hello.nuon
demo.nu           end-to-end demo, runs under demo/.work
demo/hello-src/   tiny local "program" used by the hello recipe
```

## Recipe format

```nu
{
  name: kitty
  version: "0.36.4"
  default_flavor: dnf
  configs: [{path: "~/.config/kitty/kitty.conf", mode: "644", content: r#'...'#}]
  flavors: {
    dnf:    {kind: system, manager: dnf, packages: [kitty]}
    source: {
      kind: build
      source: {type: git, url: "...", rev: "v0.36.4"}   # or {type: local, path: "..."}
      deps:   {dnf: [gcc python3-devel ...]}            # keyed by package manager
      flags:  ["--prefix={prefix}"]
      steps:  ["cd {src} && python3 setup.py linux-package {flags}"]
    }
  }
}
```

Placeholders available in `flags` and `steps`: `{name}`, `{version}`, `{src}`,
`{prefix}`, `{home}`, and (in `steps`) `{flags}`.

- Configs are shared by all flavors. If a target file exists with different
  content, it is copied to `<file>.zfg-bak` first.
- A `local` source path is relative to the zfg repo unless absolute.
- `--extra-flags "--a --b"` appends to `{flags}`.

## Where recipes live

`registry.nuon` lists recipe locations. Each entry is a local directory or a
git repository:

```nu
[
  {kind: local, path: "recipes"}
  {kind: git, url: "https://example.com/my-recipes", ref: "main", path: "recipes"}
]
```

Git registries are cloned into `<home>/.cache/zfg/registries/`. Recipes are
`.nuon` data and are only parsed, never executed, so a remote recipe repo cannot
run code just by being read. Build steps do run shell commands when you
install, so only install recipes you trust. Pass another registry file with
`--registry`.

## How it works

1. `build-plan` turns recipe + flavor + options into a list of actions
   (`pkg`, `fetch`, `sh`, `config`, `state`). It does no I/O.
2. `plan` and `install --dry-run` print that list.
3. `install` executes it in order and stops on the first failing command.
4. The state file (`<home>/.local/state/zfg/installed.nuon`) records what was
   installed.

## Known limits

- No uninstall, upgrade, version pinning, rollback or locking.
- No isolation: packages install into normal system or prefix paths.
- Flags and steps are passed to `sh -c` unquoted, so recipes are trusted.
- Build dependency installation supports dnf, apt and pacman.
- Nushell gotcha: in `.nuon` files, a raw string whose content starts with `#`
  directly after `r#'` fails to parse. Start the content with another character.
- The demo's git examples use local `file://` repositories as stand-ins for
  remotes. Remote HTTPS cloning uses the same code path but is not exercised.

The earlier untested design sketches are kept in `sketches/`.
