# Executing and printing plans.

export def show-plan [actions: list] {
  for a in $actions {
    print $"(ansi green)[($a.kind)](ansi reset) ($a.desc)"
    for l in ($a.detail | lines) { print $"    ($l)" }
  }
}

def run-argv [argv: list<string>] {
  run-external ($argv | first) ...($argv | skip 1)
  if $env.LAST_EXIT_CODE != 0 {
    error make {msg: $"command failed with exit code ($env.LAST_EXIT_CODE): ($argv | str join ' ')"}
  }
}

def state-file [home: path] {
  $home | path join ".local" "state" "zfg" "installed.nuon"
}

export def list-installed [home: path] {
  let f = (state-file $home)
  if ($f | path exists) { open $f } else { [] }
}

def write-config [a: record] {
  mkdir ($a.path | path dirname)
  if ($a.path | path exists) {
    if (open --raw $a.path) != $a.content {
      cp $a.path $"($a.path).zfg-bak"
      print $"    existing file differs, backed up to ($a.path).zfg-bak"
    }
  }
  $a.content | save --force $a.path
  ^chmod $a.mode $a.path
}

def record-state [a: record] {
  let f = (state-file $a.home)
  mkdir ($f | path dirname)
  let row = {
    name: $a.name
    version: $a.version
    flavor: $a.flavor
    prefix: $a.prefix
    installed_at: (date now | format date "%Y-%m-%d %H:%M:%S")
  }
  let rows = (list-installed $a.home | where name != $a.name | append $row)
  $rows | save --force $f
}

export def execute [actions: list] {
  for a in $actions {
    print $"(ansi green)==>(ansi reset) ($a.desc)"
    match $a.kind {
      "pkg" => { run-argv $a.argv }
      "fetch" => {
        if ($a.dest | path exists) { rm -rf $a.dest }
        mkdir ($a.dest | path dirname)
        run-argv [git -c advice.detachedHead=false clone --quiet --depth 1 --branch $a.rev $a.url $a.dest]
      }
      "sh" => { run-argv [sh -c $a.script] }
      "config" => { write-config $a }
      "state" => { record-state $a }
      _ => { error make {msg: $"unknown action kind '($a.kind)'"} }
    }
  }
}
