#!/usr/bin/env python3
"""Check required-reason manifests without Xcode or network access."""
from pathlib import Path
import plistlib
import tempfile
from unittest.mock import patch

import testflight


def main():
    root = Path(__file__).resolve().parents[1]
    testflight.verify_privacy(root / "Config", "KaterMobile")
    testflight.verify_privacy(root / "Config", "KaterMac")
    testflight.verify_privacy(root / "Config/TV", "KaterTV")
    testflight.verify_privacy(root / "Config/TopShelf", "KaterTopShelf")
    # Change both the source and packaged copy. A simple equality check would miss these.
    cases = 0
    with tempfile.TemporaryDirectory() as work, patch.object(testflight, "ROOT", Path(work)):
        for scheme, src, dest, omit in (
            ("KaterMobile", "", "", "3B52.1"),
            ("KaterMac", "", "", "35F9.1"),
            ("KaterTV", "", "TV", None),
            ("KaterTopShelf", "TV", "TopShelf", None),
        ):
            manifest = testflight.plist(root / "Config" / src / "PrivacyInfo.xcprivacy")
            for row in manifest["NSPrivacyAccessedAPITypes"]:
                reasons = row["NSPrivacyAccessedAPITypeReasons"]
                if omit in reasons:
                    reasons.remove(omit)
            folder = Path(work) / "Config" / dest
            folder.mkdir(parents=True, exist_ok=True)
            (folder / "PrivacyInfo.xcprivacy").write_bytes(plistlib.dumps(manifest))
            try:
                testflight.verify_privacy(folder, scheme)
            except ValueError as error:
                if "API reasons" not in str(error):
                    raise
                cases += 1
            else:
                raise ValueError(f"{scheme} accepted a wrong privacy manifest")
    print(f"Checked four target manifests and rejected {cases} invalid variants.")


if __name__ == "__main__":
    main()
