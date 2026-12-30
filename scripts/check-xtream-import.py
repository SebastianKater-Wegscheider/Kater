"""Run the Xtream import checks on loopback. Use --slow for a 65-second guide."""
import argparse
import os
from pathlib import Path
import subprocess

from xtream_fixture import xtream_fixture


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--slow", action="store_true", help="also wait for a guide taking over one minute")
    args = parser.parse_args()
    with xtream_fixture() as port:
        env = dict(os.environ, KATER_IMPORT_PORT=str(port), KATER_SLOW_IMPORT="1" if args.slow else "0")
        subprocess.run(["scripts/test.sh", "--filter", "xtreamImportRecovery"],
                       cwd=Path(__file__).resolve().parents[1], env=env, check=True)


if __name__ == "__main__":
    main()
