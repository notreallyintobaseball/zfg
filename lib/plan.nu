# Resolve one recipe + the user's choices into a concrete package spec.
#
# Resolving is pure: nothing is fetched or executed. The result carries
#   install      actions that install the package (no config files)
#   remove       actions that undo `install`; stored in the state file so the
#                package can be removed even after its recipe is gone
#   configs      config files to manage, with content hashes
#   fingerprint  hash of everything that requires a reinstall when it changes
#
# Action kinds: pkg | fetch | sh | config | rm-config | state-set | state-forget

const MANAGERS = {
  dnf: {install: [dnf install -y], remove: [dnf remove -y]}
  apt: {install: [apt-get install -y], remove: [apt-get remove -y]}
  pacman: {install: [pacman -S --needed --noconfirm], remove: [pacman -Rs --noconfirm]}
}

def detect-manager [] {
  if (which dnf | is-not-empty) { "dnf" } else if (which apt-get | is-not-empty) { "apt" } else if (which pacman | is-not-empty) { "pacman" } else {
    error make {msg: "no supported package manager found (dnf, apt, pacman); set `manager` in the desired-state file"}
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

def abs-or-root [root: path, p: string] {
  let e = ($p | str replace --regex '^~' $nu.home-dir)
  if ($e | str starts-with "/") { $e } else { $root | path join $e }
}

def pkg-action [manager: string, verb: string, pkgs: list<string>, why: string] {
  if $manager not-in ($MANAGERS | columns) {
    error make {msg: $"unsupported package manager '($manager)'"}
  }
  let argv = (priv | append ($MANAGERS | get $manager | get $verb) | append $pkgs)
  {kind: pkg, desc: $why, detail: ($argv | str join " "), argv: $argv}
}

def sh-action [desc: string, script: string] {
  {kind: sh, desc: $desc, detail: $script, script: $script}
}

# Guard against a prefix such as "/" or $HOME, because removal runs rm -rf on it.
def check-prefix [prefix: string, home: string] {
  if ($prefix | path split | length) < 3 or $prefix == $home {
    error make {msg: $"refusing prefix '($prefix)': it must be a dedicated directory at least two levels deep"}
  }
}

# o: {flavor, prefix, manager, extra_flags, home, root}   (flavor/prefix/manager may be null)
export def resolve-package [pkg: record, o: record] {
  let fname = ($o.flavor | default $pkg.default_flavor)
  if $fname not-in ($pkg.flavors | columns) {
    error make {msg: $"'($pkg.name)' has no flavor '($fname)'. Available: ($pkg.flavors | columns | str join ', ')"}
  }
  let f = ($pkg.flavors | get $fname)
  let version = ($pkg.version? | default "unversioned")
  let work = ($o.home | path join ".cache" "zfg" "build" $"($pkg.name)-($version)")
  let prefix = ($o.prefix | default ($o.home | path join ".local" "opt" $pkg.name))

  mut install = []
  mut remove = []

  if $f.kind == "system" {
    $install = [(pkg-action $f.manager install $f.packages $"install ($pkg.name) from ($f.manager)")]
    $remove = [(pkg-action $f.manager remove $f.packages $"remove ($pkg.name) via ($f.manager)")]
  } else {
    check-prefix $prefix $o.home

    let deps_by_manager = ($f.deps? | default {})
    if ($deps_by_manager | columns | is-not-empty) {
      let manager = if $o.manager != null { $o.manager } else { detect-manager }
      let deps = ($deps_by_manager | get -o $manager | default [])
      if ($deps | is-not-empty) {
        $install = ($install | append (pkg-action $manager install $deps $"build dependencies via ($manager)"))
      }
    }

    mut src = ""
    match $f.source.type {
      "local" => { $src = (abs-or-root $o.root $f.source.path) }
      "git" => {
        $src = ($work | path join "src")
        let rev = ($f.source.rev? | default "HEAD")
        $install = ($install | append {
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
      $install = ($install | append (sh-action "run build step" (render $s $vars)))
    }
    for s in ($f.remove? | default []) {
      $remove = ($remove | append (sh-action "run removal step" (render $s $vars)))
    }
    $remove = ($remove | append (sh-action $"delete ($prefix)" $"rm -rf '($prefix)'"))
  }

  let configs = ($pkg.configs? | default [] | each {|c|
    {
      path: (expand-home $c.path $o.home)
      mode: ($c.mode? | default "644")
      content: $c.content
      hash: ($c.content | hash sha256)
    }
  })

  let fingerprint = ({flavor: $fname, version: $version, install: ($install | select kind detail)}
    | to json --raw | hash sha256 | str substring 0..15)

  {
    name: $pkg.name
    version: $version
    flavor: $fname
    prefix: $prefix
    install: $install
    remove: $remove
    configs: $configs
    fingerprint: $fingerprint
  }
}
