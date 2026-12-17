#!/usr/bin/env bash
# Atomic directory rename which never replaces (or moves inside) a destination.
# Unsupported runtimes, filesystems and platforms fail closed.
set -euo pipefail
[ "$#" = 2 ] || { echo 'atomic rename requires source and destination' >&2; exit 2; }
case "$(uname -s)" in
  Linux)
    command -v python3 >/dev/null 2>&1 || { echo 'atomic rename needs Python 3 on Linux' >&2; exit 1; }
    python3 -I -B - "$1" "$2" <<'PY'
import ctypes
import os
import sys

try:
    libc = ctypes.CDLL(None, use_errno=True)
    rename = libc.renameat2
    rename.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_uint]
    rename.restype = ctypes.c_int
    result = rename(-100, os.fsencode(sys.argv[1]), -100, os.fsencode(sys.argv[2]), 1)
    if result != 0:
        raise OSError(ctypes.get_errno(), 'renameat2(RENAME_NOREPLACE) failed')
except (AttributeError, OSError) as error:
    print('atomic rename refused: {}'.format(error), file=sys.stderr)
    sys.exit(1)
PY
    ;;
  Darwin)
    # The system Ruby avoids the /usr/bin/python3 Command Line Tools stub.
    # --disable-gems and a clean environment avoid user Ruby startup hooks.
    [ -x /usr/bin/ruby ] || { echo 'atomic rename needs system Ruby on macOS' >&2; exit 1; }
    /usr/bin/env -i PATH=/usr/bin:/bin /usr/bin/ruby --disable-gems - "$1" "$2" <<'RUBY'
begin
  require 'fiddle'
  address = Fiddle::Handle::DEFAULT['renamex_np']
  rename = Fiddle::Function.new(address,
    [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_INT], Fiddle::TYPE_INT)
  result = rename.call(ARGV.fetch(0).b, ARGV.fetch(1).b, 4) # RENAME_EXCL
  if result != 0
    warn "atomic rename refused: renamex_np(RENAME_EXCL) errno #{Fiddle.last_error}"
    exit 1
  end
rescue LoadError, StandardError => error
  warn "atomic rename unavailable: #{error}"
  exit 1
end
RUBY
    ;;
  *) echo 'atomic rename unsupported on this platform' >&2; exit 1 ;;
esac
