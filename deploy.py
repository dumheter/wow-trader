"""Install just the WoWTrader add-on. Requires Python 3.11+."""

import shutil
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SOURCE = ROOT / "WoWTrader"


def deploy(config: Path) -> Path:
    if not config.is_file():
        raise ValueError("Copy deploy.example.toml to deploy.toml and set addons_dir.")
    settings = tomllib.loads(config.read_text(encoding="utf-8-sig"))
    addons = Path(settings.get("addons_dir", ""))
    if not addons.is_absolute() or addons.name.lower() != "addons" or not addons.is_dir():
        raise ValueError("addons_dir must be the full path to an existing AddOns folder.")

    dest = addons.resolve() / SOURCE.name
    files = [p for p in SOURCE.rglob("*") if p.is_file()]
    # Check before copying, including existing directory junctions inside the add-on.
    for src in files:
        target = dest / src.relative_to(SOURCE)
        if target.resolve() != target:
            raise ValueError(f"Deployment would follow a link at {target}")
    for src in files:
        target = dest / src.relative_to(SOURCE)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, target)
    return dest


if __name__ == "__main__":
    try:
        print(f"Installed WoWTrader in {deploy(ROOT / 'deploy.toml')}")
    except (OSError, ValueError, TypeError) as error:
        raise SystemExit(f"Cannot deploy WoWTrader. {error}") from error
