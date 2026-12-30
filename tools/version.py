"""The project's own version, the one place it is written.

    VERSION        the overlay's own semver; a release bumps it and writes CHANGELOG.md's
                   "未发布" section out under this number with its date
    VERIFIED_POB   the PoB release the current overlay was last verified against. PoB keeps
                   itself up to date afterwards, so this is what the hooks were written for,
                   not a promise; check_env warns when pob has moved on from it.
"""

VERSION = "0.1.0"
VERIFIED_POB = "v0.28.0"


def name():
    """The full version, tag-ready."""
    return f"v{VERSION}"
