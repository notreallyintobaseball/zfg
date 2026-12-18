# Turn a recipe + options into an ordered list of actions.
#
# Planning is pure: nothing is fetched or executed here, so `zfg plan` and
# `zfg install --dry-run` show exactly what `zfg install` would do.
#
# Action kinds: pkg | fetch | sh | config | state

const MANAGERS = {
  dnf: [dnf install -y]
  apt: [apt-get install -y]
  pacman: [pacman -S --needed --noconfirm]
}

def detect-manager [] {
  if (which dnf | is-not-empty) { "dnf" } else if (which apt-get | is-not-empty) { "apt" } else if (which pacman | is-not-empty) { "pacman" } else {
    error make {msg: "no supported package manager found (dnf, apt, pacman); pass --manager"}
  }
}

def priv [] {
  if (^id -u | into int) == 0 { [] } else { [sudo] }
}

def render [s: string, vars: record] {
  $vars | transpose k v | reduce --fold $s {|it, acc|
    $acc | str replace --all $"{($it.k)}" ($it.v | into string)
  }
}

def expand-home [p: string, home: path] {
  $p | str replace --regex '^~' $home
}

def pkg-action [manager: string, pkgs: list<string>, why: string] {
  let argv = (priv | append ($MANAGERS | get $manager) | append $pkgs)
  {kind: pkg, desc: $why, detail: ($argv | str join " "), argv: $argv}
}

# o: {flavor, home, prefix, manager, no_deps, no_config, extra_flags, root}
export def build-plan [pkg: record, o: record] {
  let fname = ($o.flavor | default $pkg.default_flavor)
  if $fname not-in ($pkg.flavors | columns) {
    error make {msg: $"'($pkg.name)' has no flavor '($fname)'. Available: ($pkg.flavors | columns | str join ', ')"}
  }
  let f = ($pkg.flavors | get $fname)
  let version = ($pkg.version? | default "unversioned")
  let work = ($o.home | path join ".cache" "zfg" "build" $"($pkg.name)-($version)")
  let prefix = ($o.prefix | default ($o.home | path join ".local" "opt" $pkg.name))

  mut actions = []
  mut src = ""

  if $f.kind == "system" {
    $actions = ($actions | append (pkg-action $f.manager $f.packages $"install ($pkg.name) from ($f.manager)"))
  } else {
    let manager = if $o.manager != null { $o.manager } else if $o.no_deps { "none" } else { detect-manager }
    if not $o.no_deps {
      let deps = ($f.deps? | default {} | get -o $manager | default [])
      if ($deps | is-not-empty) {
        $actions = ($actions | append (pkg-action $manager $deps $"build dependencies via ($manager)"))
      }
    }

    match $f.source.type {
      "local" => {
        $src = (abs-or-root $o.root $f.source.path)
      }
      "git" => {
        $src = ($work | path join "src")
        let rev = ($f.source.rev? | default "HEAD")
        $actions = ($actions | append {
          kind: fetch
          desc: $"fetch source from git ($f.source.url) @ ($rev)"
          detail: $"git clone --depth 1 --branch ($rev) ($f.source.url) ($src)"
          url: $f.source.url
          rev: $rev
          dest: $src
        })
      }
      _ => { error make {msg: $"unknown source type '($f.source.type)'"} }
    }

    let base = {name: $pkg.name, version: $version, src: $src, prefix: $prefix, home: $o.home}
    let flags = ($f.flags? | default [] | each {|x| render $x $base } | append $o.extra_flags | str join " ")
    let vars = ($base | insert flags $flags)

    for s in ($f.steps? | default []) {
      let script = (render $s $vars)
      $actions = ($actions | append {kind: sh, desc: "run build step", detail: $script, script: $script})
    }
  }

  if not $o.no_config {
    for c in ($pkg.configs? | default []) {
      let path = (expand-home $c.path $o.home)
      let lines = ($c.content | lines | length)
      $actions = ($actions | append {
        kind: config
        desc: $"write config ($path)"
        detail: $"($lines) lines, mode ($c.mode? | default '644')"
        path: $path
        mode: ($c.mode? | default "644")
        content: $c.content
      })
    }
  }

  $actions = ($actions | append {
    kind: state
    desc: "record installation"
    detail: $"($pkg.name) ($version), flavor ($fname)"
    name: $pkg.name
    version: $version
    flavor: $fname
    prefix: $prefix
    home: $o.home
  })

  $actions
}

def abs-or-root [root: path, p: string] {
  let e = ($p | str replace --regex '^~' $nu.home-dir)
  if ($e | str starts-with "/") { $e } else { $root | path join $e }
}
