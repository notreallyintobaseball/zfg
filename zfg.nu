#!/usr/bin/env nu
# zfg: a small declarative package installer written in Nushell.
#
#   nu zfg.nu list-recipes
#   nu zfg.nu show kitty
#   nu zfg.nu plan kitty --flavor source --manager dnf
#   nu zfg.nu install kitty --dry-run
#   nu zfg.nu installed

use lib/recipe.nu [recipe-dirs find-recipe list-all]
use lib/plan.nu [build-plan]
use lib/run.nu [show-plan execute list-installed]

const ROOT = (path self .)

def opts [
  flavor: any, home: any, prefix: any, manager: any,
  no_deps: bool, no_config: bool, extra_flags: string
] {
  {
    flavor: $flavor
    home: ($home | default $nu.home-dir)
    prefix: $prefix
    manager: $manager
    no_deps: $no_deps
    no_config: $no_config
    extra_flags: ($extra_flags | split row " " | where $it != "")
    root: $ROOT
  }
}

def load [name: string, o: record, registry: any] {
  let dirs = (recipe-dirs $ROOT $o.home $registry)
  find-recipe $name $dirs
}

def main [] {
  help main
}

# List recipes found in the registry
def "main list-recipes" [--home: path, --registry: path] {
  let home = ($home | default $nu.home-dir)
  list-all (recipe-dirs $ROOT $home $registry)
}

# Print a recipe as data
def "main show" [name: string, --home: path, --registry: path] {
  let o = (opts null $home null null false false "")
  load $name $o $registry | reject _file
}

# Show what an install would do, without doing it
def "main plan" [
  name: string
  --flavor (-f): string
  --home: path          # base directory for configs, cache and state (default: your home)
  --prefix: path        # install prefix for build flavors
  --manager: string     # dnf | apt | pacman (default: auto-detect)
  --no-deps             # skip build dependency installation
  --no-config           # skip writing config files
  --extra-flags: string = ""   # space-separated, appended to {flags}
  --registry: path
] {
  let o = (opts $flavor $home $prefix $manager $no_deps $no_config $extra_flags)
  let pkg = (load $name $o $registry)
  print $"(ansi attr_bold)($pkg.name)(ansi reset), recipe from ($pkg._file)"
  show-plan (build-plan $pkg $o)
}

# Install a package
def "main install" [
  name: string
  --flavor (-f): string
  --home: path
  --prefix: path
  --manager: string
  --no-deps
  --no-config
  --extra-flags: string = ""   # space-separated, appended to {flags}
  --registry: path
  --dry-run             # same as `plan`
] {
  let o = (opts $flavor $home $prefix $manager $no_deps $no_config $extra_flags)
  let pkg = (load $name $o $registry)
  let actions = (build-plan $pkg $o)
  if $dry_run {
    show-plan $actions
  } else {
    execute $actions
    print $"(ansi green)done(ansi reset): ($pkg.name) installed"
  }
}

# Show packages installed by zfg
def "main installed" [--home: path] {
  list-installed ($home | default $nu.home-dir)
}
