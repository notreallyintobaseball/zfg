# Compare the desired state (a file) with the recorded state and decide what to do.
#
# Per package the outcome is one of:
#   install        not installed yet
#   reinstall      installed, but flavor/version/build commands changed
#   update-config  installed and current, but config files drifted or changed
#   remove         installed by zfg, no longer in the desired-state file
#   keep           nothing to do

use recipe.nu [recipe-dirs find-recipe]
use plan.nu [resolve-package]

export def desired-dirs [file: path, home: path] {
  let d = (open $file)
  let base = ($file | path expand | path dirname)
  recipe-dirs $base $home ($d.registry? | default [{kind: local, path: "recipes"}])
}

# Read the desired-state file and resolve every package in it.
export def load-desired [file: path, root: path, home: path] {
  let d = (open $file)
  let dirs = (desired-dirs $file $home)
  let specs = ($d.packages | each {|e|
    if ($e | describe | str starts-with "record") { $e } else { {name: $e} }
  })
  let dupes = ($specs | get name | uniq --repeated)
  if ($dupes | is-not-empty) {
    error make {msg: $"duplicate packages in ($file): ($dupes | str join ', ')"}
  }
  $specs | each {|s|
    let pkg = (find-recipe $s.name $dirs)
    resolve-package $pkg {
      flavor: ($s.flavor? | default null)
      prefix: ($s.prefix? | default null)
      manager: ($d.manager? | default null)
      extra_flags: ($s.flags? | default [])
      home: $home
      root: $root
    }
  }
}

def disk-hash [path: string] {
  if ($path | path exists) { open --raw $path | hash sha256 } else { "" }
}

def config-write [c: record] {
  {
    kind: config
    desc: $"write config ($c.path)"
    detail: $"($c.content | lines | length) lines, mode ($c.mode)"
    path: $c.path
    mode: $c.mode
    content: $c.content
  }
}

def config-forget [c: record] {
  {
    kind: rm-config
    desc: $"remove config ($c.path)"
    detail: "only if unchanged since zfg wrote it"
    path: $c.path
    hash: $c.hash
  }
}

def state-set [d: record] {
  {
    kind: state-set
    desc: "record state"
    detail: $"($d.name) ($d.version), flavor ($d.flavor)"
    record: {
      name: $d.name
      version: $d.version
      flavor: $d.flavor
      prefix: $d.prefix
      fingerprint: $d.fingerprint
      remove: $d.remove
      configs: ($d.configs | select path hash)
    }
  }
}

def removal-actions [s: record, keep_paths: list<string>] {
  $s.remove
  | append ($s.configs | where path not-in $keep_paths | each {|c| config-forget $c })
}

def label [r: record] {
  $"($r.version) ($r.flavor)"
}

export def diff [desired: list, state: list] {
  let wanted = ($desired | get name)

  let removals = ($state | where name not-in $wanted | each {|s|
    {
      name: $s.name
      change: remove
      from: (label $s)
      to: "-"
      actions: (removal-actions $s [] | append {kind: state-forget, desc: "forget package", detail: $s.name, name: $s.name})
    }
  })

  let others = ($desired | each {|d|
    let cur = ($state | where name == $d.name | get -o 0)
    let to = (label $d)
    if $cur == null {
      {
        name: $d.name, change: install, from: "-", to: $to
        actions: ($d.install | append ($d.configs | each {|c| config-write $c }) | append (state-set $d))
      }
    } else if $cur.fingerprint != $d.fingerprint {
      {
        name: $d.name, change: reinstall, from: (label $cur), to: $to
        actions: (
          removal-actions $cur ($d.configs | get path)
          | append $d.install
          | append ($d.configs | each {|c| config-write $c })
          | append (state-set $d)
        )
      }
    } else {
      let drifted = ($d.configs | where {|c| (disk-hash $c.path) != $c.hash })
      let stale = ($cur.configs | where path not-in ($d.configs | get path))
      let recorded_differs = (($cur.configs | select path hash) != ($d.configs | select path hash))
      if ($drifted | is-empty) and ($stale | is-empty) and (not $recorded_differs) {
        {name: $d.name, change: keep, from: (label $cur), to: $to, actions: []}
      } else {
        {
          name: $d.name, change: update-config, from: (label $cur), to: $to
          actions: (
            ($stale | each {|c| config-forget $c })
            | append ($drifted | each {|c| config-write $c })
            | append (state-set $d)
          )
        }
      }
    }
  })

  $removals | append $others
}
