# zfg

Declarative package management in Nushell. You describe the packages you want
in one file. zfg compares that file with what it installed before and works out
what to install, reinstall, repair or remove.

Tested with Nushell 0.117.0. The `hello` packages are built and installed for
real in the demo. The kitty recipe is only exercised as a dry run, and its
Fedora package names and build flags are from memory and unverified.

## Quick start

```nu
nu demo.nu                                      # scripted walkthrough
nu zfg.nu plan  --home /tmp/zfg-home            # what would change
nu zfg.nu apply --home /tmp/zfg-home            # make it so
nu zfg.nu installed --home /tmp/zfg-home
```

`--home` redirects config files, the build cache and the state file, so it is
safe to try things. Without it, zfg uses your real home directory.

## The desired-state file

`system.nuon` is the only thing you edit:

```nu
{
  manager: dnf                                  # for build dependencies (default: auto-detect)
  registry: [                                   # where recipes come from (default: ./recipes)
    {kind: local, path: "recipes"}
    {kind: git, url: "https://example.com/my-recipes", ref: "main", path: "recipes"}
  ]
  packages: [
    {name: kitty, flavor: source, flags: ["--debug"]}   # pick a flavor, add build flags
    hello                                               # bare name = recipe's default flavor
  ]
}
```

Package entries accept `name`, `flavor`, `flags` (appended to the recipe's
build flags) and `prefix`.

## How reconciliation works

`apply` resolves every package in the file and compares it with the state file
(`<home>/.local/state/zfg/installed.nuon`):

| Situation | Change | What happens |
|---|---|---|
| In the file, not installed | `install` | install, write configs, record state |
| In the file, flavor/version/build commands changed | `reinstall` | undo the old install, install the new one |
| Installed and current, config file edited by hand, deleted or changed in the recipe | `update-config` | rewrite the config (the old file is kept as `.zfg-bak`) |
| Installed by zfg, no longer in the file | `remove` | run the stored removal commands, delete unmodified configs |
| Everything matches | `keep` | nothing |

Details that matter:

- Removals run before installs.
- A package is only recorded in the state file after all of its actions
  succeed. A failed `apply` stops at the failing command, and the next `apply`
  retries that package.
- Removal commands are stored in the state file at install time, so a package
  can be removed even after its recipe has been deleted or changed.
- zfg only removes packages it recorded itself. Anything else on the machine is
  never touched.
- Config files that were edited by hand after zfg wrote them are left in place
  on removal, with a warning.
- Build dependencies (for example `-devel` packages) are not removed when the
  package that needed them is removed.

## Recipes

A recipe describes one package and its flavors. It is plain `.nuon` data and is
only parsed, never executed, so a remote recipe repository cannot run code just
by being read. Build and removal steps do run as shell commands during
`apply`, so only use recipes you trust.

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
      remove: ["rm -f {home}/.local/bin/kitty"]         # extra undo steps
    }
  }
}
```

- Placeholders in `flags`, `steps` and `remove`: `{name}`, `{version}`, `{src}`,
  `{prefix}`, `{home}`, and `{flags}` in `steps`/`remove`.
- Build flavors are removed by running `remove` and then `rm -rf {prefix}`. zfg
  refuses prefixes that are `/`, your home, or fewer than two levels deep.
- A `local` source path is relative to the zfg repo unless absolute.
- Relative `local` registry paths are relative to the desired-state file.
- Nushell gotcha: in `.nuon` files, a raw string whose content starts with `#`
  directly after `r#'` fails to parse. Start the content with another character.

## Layout

```
system.nuon          example desired-state file
zfg.nu               CLI: plan, apply, installed, list-recipes, show
lib/reconcile.nu     desired file + state -> per-package changes
lib/plan.nu          recipe + choices -> install/remove actions (pure)
lib/recipe.nu        registries, recipe lookup and validation
lib/run.nu           state file, plan display, execution
recipes/             kitty.nuon (dnf + source flavors), hello.nuon
demo.nu              declarative walkthrough, runs under demo/.work
demo/hello-src/      tiny local "program" used by the hello recipe
sketches/            earlier untested design sketches
```

## Known limits

- No upgrade detection beyond recipe changes: bumping `version` in a recipe
  triggers a reinstall, but zfg does not check upstream for new versions.
- No version locking, rollback, or isolation. Packages install into normal
  system or prefix paths.
- Flags and steps are passed to `sh -c` unquoted, so recipes are trusted.
- Dependency installation and system flavors support dnf, apt and pacman.
- The demo's git examples use local `file://` repositories as stand-ins for
  remotes. HTTPS cloning uses the same code path but is not exercised.
