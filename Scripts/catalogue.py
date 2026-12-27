"""The contracts of the 135 profiles, from Swift-Diagram-Catalog.

A checkout that SwiftPM resolved is used as it is. Without one, the lowest version that Package.swift accepts, or the branch that
it names, is cloned once into `.build/contracts`."""
import json
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
URL = "https://github.com/ThorFuchs/Swift-Diagram-Catalog.git"
FOLDER = "Sources/DiagramProfiles/Catalog/contracts"


def folder():
    resolved = ROOT / ".build/checkouts/Swift-Diagram-Catalog" / FOLDER
    if resolved.is_dir():
        return resolved
    manifest = (ROOT / "Package.swift").read_text(encoding="utf-8")
    version = re.search(re.escape(URL) + r'", (?:from|branch): "([^"]+)"', manifest)[1]
    clone = ROOT / ".build/contracts" / version
    if not (clone / FOLDER).is_dir():
        subprocess.run(["git", "clone", "-q", "--depth", "1", "--branch", version, URL, str(clone)], check=True)
    return clone / FOLDER


def contracts(selectors):
    """`{selector: contract}` as the catalogue has them."""
    base = folder()
    return {key: json.loads((base / f"{key}.json").read_text(encoding="utf-8")) for key in selectors}


def drawn(root):
    """What the evidence needs of every profile: the example that this package draws, and the purpose and origin of its contract."""
    examples = json.loads((root / "Sources/ChartGraphicsCore/Examples.json").read_text(encoding="utf-8"))
    return {key: {"example": examples[key], "purpose": contract["semantics"]["purpose"], "origin": contract["origin"]}
            for key, contract in contracts(examples).items()}
