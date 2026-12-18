#!/usr/bin/env nu
# End-to-end demo. Safe to run anywhere: everything happens under demo/.work,
# nothing needs root, and the kitty examples are dry runs.
#
#   nu demo.nu

const ROOT = (path self .)

def --wrapped zfg [...args] {
  run-external $nu.current-exe ($ROOT | path join "zfg.nu") ...$args
}

def banner [text: string] {
  print $"\n(ansi cyan_bold)### ($text)(ansi reset)"
}

def --wrapped git-quiet [dir: path, ...args] {
  ^git -C $dir -c user.name=demo -c user.email=demo@example.com ...$args
}

let work = ($ROOT | path join "demo" ".work")
let home = ($work | path join "home")
if ($work | path exists) { rm -rf $work }
mkdir $home

banner "1. Recipes in the registry"
zfg list-recipes --home $home

banner "2. A recipe is plain data (kitty)"
print "flavors in recipes/kitty.nuon:"
open ($ROOT | path join "recipes" "kitty.nuon") | get flavors | columns | str join ", " | print

banner "3. Kitty, flavor dnf (dry run)"
zfg plan kitty --manager dnf --home $home

banner "4. Kitty, flavor source with an extra build flag (dry run)"
zfg plan kitty --flavor source --manager dnf --home $home --extra-flags "--debug"

banner "5. Real install: hello, built from a local directory"
zfg install hello --home $home
print "running the installed binary:"
run-external ($home | path join ".local" "bin" "hello")
print "config written:"
open --raw ($home | path join ".config" "hello" "hello.conf") | print

banner "6. Re-install after hand-editing the config (a backup is kept)"
"greeting = hacked\n" | save --force ($home | path join ".config" "hello" "hello.conf")
zfg install hello --home $home | ignore
let conf = ($home | path join ".config" "hello" "hello.conf")
print "restored config:"
open --raw $conf | print
print "backup of the hand-edited file:"
open --raw $"($conf).zfg-bak" | print

banner "7. Recipes and sources from git"
# Fake "remote" 1: the program source, tagged v2.0
let src_repo = ($work | path join "hello-remote")
mkdir $src_repo
cp ($ROOT | path join "demo" "hello-src" "build.sh") $src_repo
^git init --quiet -b main $src_repo
git-quiet $src_repo add .
git-quiet $src_repo commit --quiet -m "hello 2.0"
git-quiet $src_repo tag v2.0

# Fake "remote" 2: a recipe repository whose recipe points at the source repo
let recipe_repo = ($work | path join "recipes-remote")
mkdir ($recipe_repo | path join "recipes")
{
  name: hello-git
  version: "2.0"
  default_flavor: git
  configs: []
  flavors: {
    git: {
      kind: build
      source: {type: git, url: $"file://($src_repo)", rev: "v2.0"}
      flags: ["--prefix={prefix}", "--greeting=hello-from-git"]
      steps: [
        "sh {src}/build.sh {flags}"
        "mkdir -p {home}/.local/bin && ln -sf {prefix}/bin/hello {home}/.local/bin/hello-git"
      ]
    }
  }
} | to nuon --indent 2 | save --force ($recipe_repo | path join "recipes" "hello-git.nuon")
^git init --quiet -b main $recipe_repo
git-quiet $recipe_repo add .
git-quiet $recipe_repo commit --quiet -m "add hello-git recipe"

# A registry that lists the local recipes plus the remote recipe repository
let registry = ($work | path join "registry.nuon")
[
  {kind: local, path: ($ROOT | path join "recipes")}
  {kind: git, url: $"file://($recipe_repo)", ref: "main", path: "recipes"}
] | to nuon --indent 2 | save --force $registry

print "recipes visible with the git registry:"
zfg list-recipes --home $home --registry $registry

zfg install hello-git --home $home --registry $registry
print "running the git-built binary:"
run-external ($home | path join ".local" "bin" "hello-git")

banner "8. What zfg has installed"
zfg installed --home $home

print $"\n(ansi green)demo finished(ansi reset). Files are under ($work)"
