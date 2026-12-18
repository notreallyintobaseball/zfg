#!/bin/sh
# Stand-in for a real build system (setup.py, make, cargo, ...).
set -e

prefix=/usr/local
greeting=hello
for arg in "$@"; do
  case "$arg" in
    --prefix=*) prefix="${arg#*=}" ;;
    --greeting=*) greeting="${arg#*=}" ;;
  esac
done

mkdir -p "$prefix/bin"
printf '#!/bin/sh\necho "%s from zfg"\n' "$greeting" > "$prefix/bin/hello"
chmod +x "$prefix/bin/hello"
echo "built hello into $prefix"
