"""The project's version, the one place it is assembled.

    name()   "v0.28.0-zh1": the pinned PoB release names what the overlay is verified
             against; zh<N> counts the batches of user-visible change within that pin
             (translation batches, tool fixes, a data re-extraction after a game patch —
             one batch each).

A release: bump ZH here, or bump the pin in tools/fetch_pob.py and reset ZH to 1; write
the "未发布" section of CHANGELOG.md out as name() with its date; run the release checks
(fetchpob, checkenv, rebuild, selftest with 0 FAIL); tag name(). The tag and the release
notes say which game build the shipped build/zh was extracted from.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # -I leaves the folder of the script out of sys.path
import fetch_pob

ZH = 1


def name():
    """The full version, tag-ready: the pinned PoB release, then the batch count."""
    return fetch_pob.RELEASE_TAG + f"-zh{ZH}"
