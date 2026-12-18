# UNTESTED sketch: minimal content-addressed store with derivations as records.

const STORE = "/tmp/nustore"

# A derivation is a record. Its output path is the hash of its inputs,
# and dependency paths are inside the hash, so changes propagate.
def drv [name: string, build: string, deps: list = []] {
  let spec = {name: $name, build: $build, deps: ($deps | get out)}
  let h = ($spec | to json -r | hash sha256 | str substring 0..31)
  $spec | insert out $"($STORE)/($h)-($name)" | insert inputs $deps
}

# Build a derivation (and its deps) if it isn't in the store yet
def realise [d: record] {
  if ($d.out | path exists) { return $d.out }
  $d.inputs | each {|i| realise $i }

  let tmp = $"($d.out).tmp"
  mkdir $tmp
  let path = ($d.deps | each {|p| $"($p)/bin" } | str join ":")
  with-env {out: $tmp, PATH: $path} {
    ^sh -c $d.build            # swap for `bwrap ...` to sandbox it
  }
  mv $tmp $d.out
  $d.out
}

# "Packages" are just functions
def hello [] {
  drv "hello" r#'
mkdir -p $out/bin
printf '#!/bin/sh\necho hi\n' > $out/bin/hello
chmod +x $out/bin/hello
'#
}

def greeter [] {
  drv "greeter" r#'
mkdir -p $out/bin
ln -s "$(command -v hello)" $out/bin/greet
'# [(hello)]
}

realise (greeter)
