# UNTESTED sketch: global declarative package manager (no store isolation).
#
# Desired state lives in a .nuon file, for example packages.nuon:
#   { apt: [git ripgrep neovim], cargo: [nu bat] }

const BACKENDS = {
  apt: {
    list:    {|| ^apt-mark showmanual | lines }
    install: {|pkgs| ^sudo apt-get install -y ...$pkgs }
    remove:  {|pkgs| ^sudo apt-get remove -y ...$pkgs }
  }
  cargo: {
    list:    {|| ^cargo install --list | lines | where $it !~ '^\s' | parse '{name} v{rest}' | get name }
    install: {|pkgs| ^cargo install ...$pkgs }
    remove:  {|pkgs| ^cargo uninstall ...$pkgs }
  }
}

def state-file [] {
  "~/.local/state/zfg/managed.nuon" | path expand
}

def plan [wanted: record, managed: record] {
  $wanted | transpose backend pkgs | each {|row|
    let have = (do ($BACKENDS | get $row.backend).list)
    let prev = ($managed | get -o $row.backend | default [])
    {
      backend: $row.backend
      add:    ($row.pkgs | where $it not-in $have)
      remove: ($prev | where $it not-in $row.pkgs)   # only things we installed before
    }
  }
}

def "main plan" [config: path] {
  let sf = (state-file)
  let managed = (if ($sf | path exists) { open $sf } else { {} })
  plan (open $config) $managed
}

def "main apply" [config: path] {
  let wanted = (open $config)
  let sf = (state-file)
  let managed = (if ($sf | path exists) { open $sf } else { {} })

  let steps = (plan $wanted $managed)
  $steps | print
  for s in $steps {
    let b = ($BACKENDS | get $s.backend)
    if ($s.add | is-not-empty)    { do $b.install $s.add }
    if ($s.remove | is-not-empty) { do $b.remove  $s.remove }
  }
  mkdir ($sf | path dirname)
  $wanted | save -f $sf
}

def main [] { help main }
