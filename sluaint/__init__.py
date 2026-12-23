"""sluaint, a linter for Second Life SLua scripts.

This package is the launcher: it finds the native sluaint binary, or downloads
the one published for this machine, and runs it with the arguments it was
given. The checker itself is the binary.
"""

from ._version import __version__

__all__ = ["__version__"]
