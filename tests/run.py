"""Run isolated regression tests with Python 3, Lua 5.4 and luac on PATH."""
from pathlib import Path
import re
import subprocess
import tempfile

TESTS = Path(__file__).resolve().parent
SOURCE = TESTS.parent / "lua"


# Adapt only the GLua operators and comment styles used by this addon.
# Keep quoted strings intact and preserve the original source line numbers.
def translate(text):
    operators = {"!": " not ", "!=": "~=", "&&": " and ", "||": " or "}
    tokens = r'''--[^\n]*|//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|!=|!|&&|\|\|'''

    def replace(match):
        token = match.group()
        if token.startswith("/*"):
            return " " + ("\n" * token.count("\n")) + " "
        if token.startswith("//"):
            return "--" + token[2:]
        return operators.get(token, token)

    return re.sub(tokens, replace, text)


def main():
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp)
        files = sorted(SOURCE.rglob("*.lua"))
        for file in files:
            target = work / "lua" / file.relative_to(SOURCE)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(translate(file.read_text(encoding="utf8")).encode())
            subprocess.run(["luac", "-p", target], check=True)
        print(f"PASS  parsed {len(files)} addon Lua files", flush=True)

        for case in sorted(TESTS.glob("*.lua")):
            if case.name != "maps.lua":
                subprocess.run(["lua", case], cwd=work, check=True)
        for realm in ("server", "client"):
            for mode in ("disabled", "plain", "invalid", "active"):
                subprocess.run(["lua", TESTS / "maps.lua", realm, mode], cwd=work / "lua", check=True)


if __name__ == "__main__":
    main()
