#!/usr/bin/env nu
# Declarative demo: we only ever edit the desired-state file and run `apply`.
# zfg works out what to install, reinstall, repair or remove.
#
# Everything happens under demo/.work, nothing needs root, and the kitty
# examples are dry runs.
#
#   nu demo.nu

const ROOT = (path self .)

def --wrapped zfg [...args] {
  run-external $nu.current-exe ($ROOT | path join "zfg.nu") ...$args
}

def --wrapped git-quiet [dir: path, ...args] {
  ^git -C $dir -c user.name=demo -c user.email=demo@example.com ...$args
}

def banner [text: string] {
  print $"\n(ansi cyan_bold)### ($text)(ansi reset)"
}

def show-file [path: path] {
  print $"(ansi dark_gray)--- ($path | path basename) ---(ansi reset)"
  open --raw $path | print
}

let work = ($ROOT | path join "demo" ".work")
let home = ($work | path join "home")
let desired = ($work | path join "system.nuon")
if ($work | path exists) { rm -rf $work }
mkdir $home

# Two fake "remotes" so the git paths are exercised without network access:
# a source repository tagged v2.0, and a recipe repository pointing at it.
let src_repo = ($work | path join "hello-remote")
mkdir $src_repo
cp ($ROOT | path join "demo" "hello-src" "build.sh") $src_repo
^git init --quiet -b main $src_repo
git-quiet $src_repo add .
git-quiet $src_repo commit --quiet -m "hello 2.0"
git-quiet $src_repo tag v2.0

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
      remove: ["rm -f {home}/.local/bin/hello-git"]
    }
  }
} | to nuon --indent 2 | save --force ($recipe_repo | path join "recipes" "hello-git.nuon")
^git init --quiet -b main $recipe_repo
git-quiet $recipe_repo add .
git-quiet $recipe_repo commit --quiet -m "add hello-git recipe"

let registry = [
  {kind: local, path: ($ROOT | path join "recipes")}
  {kind: git, url: $"file://($recipe_repo)", ref: "main", path: "recipes"}
]

def write-desired [packages: list] {
  {registry: $registry, packages: $packages}
  | to nuon --indent 2
  | save --force $desired
}

def hello-bin [name: string = "hello"] {
  $home | path join ".local" "bin" $name
}

# ---------------------------------------------------------------------------
banner "1. Desired state: just `hello`"
write-desired [hello]
show-file $desired
print "plan:"
zfg plan --file $desired --home $home

banner "2. apply"
zfg apply --file $desired --home $home
print "installed binary says:"
run-external (hello-bin)

banner "3. Run plan again: already in sync, nothing happens"
zfg plan --file $desired --home $home

banner "4. Edit the file: add hello-git (from the git registry) and pass a flag to hello"
write-desired [
  {name: hello, flags: ["--greeting=howdy"]}
  hello-git
]
show-file $desired
zfg apply --file $desired --home $home
print "binaries now say:"
run-external (hello-bin)
run-external (hello-bin "hello-git")

banner "5. Drift: someone edits ~/.config/hello/hello.conf by hand"
let conf = ($home | path join ".config" "hello" "hello.conf")
"greeting = hacked\n" | save --force $conf
zfg apply --file $desired --home $home
print "config is restored:"
open --raw $conf | print
print "hand edit kept as backup:"
open --raw $"($conf).zfg-bak" | print

banner "6. Edit the file: remove `hello`"
write-desired [hello-git]
show-file $desired
zfg apply --file $desired --home $home
print $"hello binary still exists? (hello-bin | path exists)"
print $"hello config still exists? ($conf | path exists)"
print $"hello-git binary still exists? (hello-bin "hello-git" | path exists)"

banner "7. What zfg manages now"
zfg installed --home $home

banner "8. Kitty from the desired state (dry run only; needs a real Fedora to apply)"
let kitty_home = ($work | path join "kitty-home")
mkdir $kitty_home
{
  manager: dnf
  registry: $registry
  packages: [{name: kitty, flavor: source, flags: ["--debug"]}]
} | to nuon --indent 2 | save --force ($work | path join "kitty.nuon")
zfg plan --file ($work | path join "kitty.nuon") --home $kitty_home

print $"\n(ansi green)demo finished(ansi reset). Files are under ($work)"
