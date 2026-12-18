# State file, plan display and execution.

def state-file [home: path] {
  $home | path join ".local" "state" "zfg" "installed.nuon"
}

export def list-installed [home: path] {
  let f = (state-file $home)
  if ($f | path exists) { open $f } else { [] }
}

def save-state [home: path, rows: list] {
  let f = (state-file $home)
  mkdir ($f | path dirname)
  $rows | save --force $f
}

def run-argv [argv: list<string>] {
  run-external ($argv | first) ...($argv | skip 1)
  if $env.LAST_EXIT_CODE != 0 {
    error make {msg: $"command failed with exit code ($env.LAST_EXIT_CODE): ($argv | str join ' ')"}
  }
}

def write-config [a: record] {
  mkdir ($a.path | path dirname)
  if ($a.path | path exists) {
    if (open --raw $a.path) != $a.content {
      cp $a.path $"($a.path).zfg-bak"
      print $"      existing file differs, backed up to ($a.path).zfg-bak"
    }
  }
  $a.content | save --force $a.path
  ^chmod $a.mode $a.path
}

def forget-config [a: record] {
  if not ($a.path | path exists) { return }
  if (open --raw $a.path | hash sha256) == $a.hash {
    rm $a.path
  } else {
    print $"      ($a.path) was modified by hand, leaving it in place"
  }
}

def exec-action [a: record, home: path] {
  match $a.kind {
    "pkg" => { run-argv $a.argv }
    "fetch" => {
      if ($a.dest | path exists) { rm -rf $a.dest }
      mkdir ($a.dest | path dirname)
      run-argv [git -c advice.detachedHead=false clone --quiet --depth 1 --branch $a.rev $a.url $a.dest]
    }
    "sh" => { run-argv [sh -c $a.script] }
    "config" => { write-config $a }
    "rm-config" => { forget-config $a }
    "state-set" => {
      let row = ($a.record | insert installed_at (date now | format date "%Y-%m-%d %H:%M:%S"))
      let rows = (list-installed $home | where name != $a.record.name | append $row)
      save-state $home $rows
    }
    "state-forget" => {
      let rows = (list-installed $home | where name != $a.name)
      save-state $home $rows
    }
    _ => { error make {msg: $"unknown action kind '($a.kind)'"} }
  }
}

export def show-plan [changes: list] {
  print ($changes | select name change from to | table)
  let pending = ($changes | where change != keep)
  if ($pending | is-empty) {
    print $"(ansi green)In sync: nothing to do.(ansi reset)"
    return
  }
  for c in $pending {
    print $"\n(ansi attr_bold)($c.name)(ansi reset): ($c.change)"
    for a in ($c.actions | where kind not-in [state-set state-forget]) {
      print $"  (ansi green)[($a.kind)](ansi reset) ($a.desc)"
      for l in ($a.detail | lines) { print $"      ($l)" }
    }
  }
}

# Removals run first, so a package can be replaced by another that conflicts with it.
export def execute [changes: list, home: path] {
  let pending = ($changes | where change != keep)
  let ordered = ($pending | where change == remove | append ($pending | where change != remove))
  for c in $ordered {
    print $"(ansi green_bold)($c.change) ($c.name)(ansi reset)"
    for a in $c.actions {
      print $"  (ansi green)==>(ansi reset) ($a.desc)"
      exec-action $a $home
    }
  }
  print $"(ansi green)apply finished(ansi reset): ($ordered | length) package\(s\) changed"
}
