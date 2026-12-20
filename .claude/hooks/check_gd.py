"""Hook Claude Code (PostToolUse sur Edit|Write|MultiEdit) : vérifie la syntaxe
d'un script GDScript modifié avec Godot 4.7.2 (--check-only), sans rien modifier.

- Fichier qui n'est pas un .gd, hors du projet ou dans un dossier ignoré par
  Godot (.gdignore, .godot/) : rien à faire, sortie 0.
- Script correct : sortie 0, silencieuse.
- Erreur de syntaxe ou de typage : sortie 2 et les erreurs sur stderr, que Claude
  reçoit et doit corriger tout de suite.
- Godot introuvable ou trop lent : avertissement non bloquant (sortie 1).

Chemin de Godot : variable d'environnement GODOT_BIN, sinon le chemin par défaut
ci-dessous.
"""

import json
import os
import subprocess
import sys
from pathlib import Path

DEFAULT_GODOT = (
    r"C:\Users\timot\Documents\Godot\Godot_v4.7.2-stable_win64.exe"
    r"\Godot_v4.7.2-stable_win64_console.exe"
)
TIMEOUT_S = 90
MAX_LINES = 40

PROJECT = Path(__file__).resolve().parents[2]


def ignored_by_godot(path: Path) -> bool:
    """Vrai si un dossier entre le fichier et la racine du projet est ignoré par Godot."""
    rel_parts = path.relative_to(PROJECT).parts
    if rel_parts and rel_parts[0] == ".godot":
        return True
    folder = PROJECT
    for part in rel_parts[:-1]:
        folder = folder / part
        if (folder / ".gdignore").exists():
            return True
    return False


def main() -> int:
    try:
        sys.stderr.reconfigure(encoding="utf-8")
    except (AttributeError, ValueError):
        pass
    try:
        data = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        return 0
    tool_input = data.get("tool_input") or {}
    tool_response = data.get("tool_response") or {}
    raw = tool_input.get("file_path") or (
        tool_response.get("filePath") if isinstance(tool_response, dict) else None
    )
    if not raw or not str(raw).lower().endswith(".gd"):
        return 0

    path = Path(raw).resolve()
    try:
        path.relative_to(PROJECT)
    except ValueError:
        return 0  # hors de ce projet
    if not path.exists() or ignored_by_godot(path):
        return 0

    godot = os.environ.get("GODOT_BIN") or DEFAULT_GODOT
    if not Path(godot).exists():
        print(f"check_gd : Godot introuvable ({godot}) ; syntaxe non vérifiée.", file=sys.stderr)
        return 1

    res_path = "res://" + path.relative_to(PROJECT).as_posix()
    cmd = [godot, "--headless", "--path", str(PROJECT), "--check-only", "-s", res_path]
    try:
        proc = subprocess.run(cmd, capture_output=True, timeout=TIMEOUT_S)
    except subprocess.TimeoutExpired:
        print(f"check_gd : Godot n'a pas répondu en {TIMEOUT_S} s pour {res_path} ; syntaxe non vérifiée.", file=sys.stderr)
        return 1

    out = (proc.stdout + proc.stderr).decode("utf-8", errors="replace")
    error_lines = [
        line for line in out.splitlines()
        if "ERROR" in line or line.lstrip().startswith("at:")
    ]
    if proc.returncode == 0 and not any("SCRIPT ERROR" in l or "Parse Error" in l for l in error_lines):
        return 0

    shown = error_lines[:MAX_LINES] or out.strip().splitlines()[-MAX_LINES:]
    print(
        f"Godot 4.7.2 --check-only a trouvé des erreurs dans {res_path} "
        f"(code {proc.returncode}). Corrige-les avant toute autre modification. "
        "Une erreur peut aussi venir d'un script dont celui-ci dépend.",
        file=sys.stderr,
    )
    for line in shown:
        print(line, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
