# Recipe discovery, loading and validation.
#
# Recipes are plain data (.nuon). Loading one never executes code, so recipes
# fetched from a remote git registry are safe to read.

def abs-or-join [root: path, p: string] {
  if ($p | str starts-with "/") { $p } else { $root | path join $p }
}

# Resolve every registry entry to a local directory of recipes.
# Git registries are cloned (or updated) under <home>/.cache/zfg/registries.
export def recipe-dirs [root: path, home: path, registry?: path] {
  let reg_file = if $registry != null { $registry } else { $root | path join "registry.nuon" }
  open $reg_file | each {|e|
    match $e.kind {
      "local" => { abs-or-join $root $e.path }
      "git" => {
        let cache = ($home | path join ".cache" "zfg" "registries" ($e.url | hash sha256 | str substring 0..11))
        if ($cache | path exists) {
          do -i { ^git -C $cache pull --ff-only --quiet } | ignore
        } else {
          mkdir ($cache | path dirname)
          let ref = ($e.ref? | default "main")
          ^git clone --quiet --depth 1 --branch $ref $e.url $cache
        }
        $cache | path join ($e.path? | default ".")
      }
      _ => { error make {msg: $"unknown registry kind '($e.kind)'"} }
    }
  }
}

export def validate [r: record, file: string] {
  for k in [name flavors default_flavor] {
    if $k not-in ($r | columns) {
      error make {msg: $"($file): missing required field '($k)'"}
    }
  }
  if $r.default_flavor not-in ($r.flavors | columns) {
    error make {msg: $"($file): default_flavor '($r.default_flavor)' is not one of ($r.flavors | columns | str join ', ')"}
  }
  for f in ($r.flavors | transpose name spec) {
    if ($f.spec.kind? | default "") not-in [system build] {
      error make {msg: $"($file): flavor '($f.name)' needs kind: system or build"}
    }
  }
}

export def find-recipe [name: string, dirs: list<string>] {
  let hits = ($dirs | each {|d| $d | path join $"($name).nuon" } | where {|p| $p | path exists })
  if ($hits | is-empty) {
    error make {msg: $"recipe '($name)' not found in: ($dirs | str join ', ')"}
  }
  let file = ($hits | first)
  let r = (open $file)
  validate $r $file
  $r | insert _file $file
}

# One summary row per available recipe.
export def list-all [dirs: list<string>] {
  $dirs | each {|d|
    glob ($d | path join "*.nuon") | each {|f|
      let r = (open $f)
      {
        name: $r.name
        version: ($r.version? | default "-")
        default: $r.default_flavor
        flavors: ($r.flavors | columns | str join ",")
        recipe_from: $"($f | path dirname | path basename)/($f | path basename)"
      }
    }
  } | flatten
}
