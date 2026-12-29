#!/bin/sh
# Names the libraries of the system that a static Linux binary holds, for LIBRARIES.txt in the
# archive of a release: see "The C and C++ runtime libraries" in NOTICE.md.
set -e
package() { dpkg-query -W -f '${source:Package} ${source:Version}' "$1"; }
glibc=$(package libc6-dev)
gcc=$(package "libstdc++-$(g++ -dumpversion | cut -d. -f1)-dev")
if [ -z "$glibc" ] || [ -z "$gcc" ]; then
  echo "cannot tell which C and C++ libraries the binary holds" >&2
  exit 1
fi
. /etc/os-release
cat <<TEXT
This binary of sluaint is linked statically. It holds, unmodified, from $PRETTY_NAME:

  GNU C Library      source package: $glibc
                     GNU Lesser General Public License 2.1 or later (LGPL-2.1.txt)
                     https://launchpad.net/ubuntu/+source/glibc
  libstdc++, libgcc  source package: $gcc
                     GNU General Public License 3 with the GCC Runtime Library Exception 3.1

NOTICE.md says how to build sluaint with another version of them.
TEXT
