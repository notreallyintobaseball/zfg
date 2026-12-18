#!/usr/bin/env nu
# zfg: declarative package management in Nushell.
#
# You describe the machine you want in a file (default: system.nuon). zfg
# compares that file with what it installed before and works out the changes.
#
#   nu zfg.nu plan                 # show what would change
#   nu zfg.nu apply                # make the machine match the file
#   nu zfg.nu installed            # what zfg currently manages
#   nu zfg.nu list-recipes
#   nu zfg.nu show kitty

use lib/recipe.nu [find-recipe list-all]
use lib/reconcile.nu [desired-dirs load-desired diff]
use lib/run.nu [show-plan execute list-installed]

const ROOT = (path self .)

def reconcile [file: path, home: path] {
  let desired = (load-desired $file $ROOT $home)
  diff $desired (list-installed $home)
}

def main [] {
  help main
}

# Show what must change to reach the desired state. Changes nothing.
def "main plan" [
  --file (-f): path = "system.nuon"   # desired-state file
  --home: path                        # base dir for configs, cache and state (default: your home)
] {
  let home = ($home | default $nu.home-dir)
  show-plan (reconcile $file $home)
}

# Make the machine match the desired-state file
def "main apply" [
  --file (-f): path = "system.nuon"
  --home: path
  --dry-run                           # same as `plan`
] {
  let home = ($home | default $nu.home-dir)
  let changes = (reconcile $file $home)
  if $dry_run {
    show-plan $changes
  } else {
    show-plan $changes
    print ""
    execute $changes $home
  }
}

# Packages zfg currently manages
def "main installed" [--home: path] {
  list-installed ($home | default $nu.home-dir) | select name version flavor prefix installed_at
}

# Recipes available through the registries in the desired-state file
def "main list-recipes" [--file (-f): path = "system.nuon", --home: path] {
  let home = ($home | default $nu.home-dir)
  list-all (desired-dirs $file $home)
}

# Print a recipe as data
def "main show" [name: string, --file (-f): path = "system.nuon", --home: path] {
  let home = ($home | default $nu.home-dir)
  find-recipe $name (desired-dirs $file $home) | reject _file
}
