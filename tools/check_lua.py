"""Structural Luau checker: block keywords and bracket balance, plus a few
common-mistake lints. Not a full parser. Usage: py -I check_lua.py <dir>"""
import re
import sys
from pathlib import Path

TOKEN = re.compile(
    r"""
    (?P<lcomment>--\[(?P<eq1>=*)\[.*?\](?P=eq1)\])
  | (?P<comment>--[^\n]*)
  | (?P<lstring>\[(?P<eq2>=*)\[.*?\](?P=eq2)\])
  | (?P<string>"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')
  | (?P<istring>`(?:\\.|[^`\\])*`)
  | (?P<name>[A-Za-z_][A-Za-z0-9_]*)
  | (?P<number>0[xX][0-9a-fA-F_]+|\d[\d_]*\.?\d*(?:[eE][+-]?\d+)?|\.\d+)
  | (?P<op>\.\.\.|\.\.=?|==|~=|<=|>=|//=?|::|->|[-+*/%^#<>=(){}\[\];:,.?|&]|[+\-*/%^]=)
  | (?P<nl>\n)
  | (?P<ws>[ \t\r]+)
  | (?P<bad>.)
    """,
    re.S | re.X,
)

EXPR_PREV = {"=", "(", ",", "{", "[", "return", "and", "or", "not", "..", "==", "~=", "<", ">", "<=", ">=",
             "+", "-", "*", "/", "//", "%", "^", "#", "+=", "-=", "*=", "/=", "..=", "then", "else"}
# 'then'/'else' handled specially below


def check(path: Path):
    src = path.read_text(encoding="utf-8")
    errs = []
    stack = []  # (kw, line)
    line = 1
    prev = None
    prev2 = None
    pending_do = 0
    expr_if_depth = []  # track expression-ifs: count of 'then'/'else' expected
    for m in TOKEN.finditer(src):
        kind = m.lastgroup
        text = m.group(0)
        if kind in ("comment", "ws"):
            continue
        if kind in ("lcomment", "lstring", "string", "istring"):
            line += text.count("\n")
            prev2, prev = prev, "<str>"
            continue
        if kind == "nl":
            line += 1
            continue
        if kind == "bad":
            errs.append(f"{line}: unexpected character {text!r}")
            continue
        tok = text
        if kind == "name":
            if tok == "if":
                # expression-if when it follows an operator / opener / return
                if prev in EXPR_PREV and prev not in ("then", "else") or (prev in ("then", "else") and stack and stack[-1][0] == "eif"):
                    stack.append(("eif", line))
                else:
                    stack.append(("if", line))
            elif tok in ("function",):
                stack.append(("function", line))
            elif tok in ("for", "while"):
                stack.append((tok, line))
                pending_do += 1
            elif tok == "do":
                if pending_do > 0:
                    pending_do -= 1
                else:
                    stack.append(("do", line))
            elif tok == "repeat":
                stack.append(("repeat", line))
            elif tok == "until":
                if not stack or stack[-1][0] != "repeat":
                    errs.append(f"{line}: 'until' without repeat (top={stack[-1] if stack else None})")
                else:
                    stack.pop()
            elif tok == "else" or tok == "elseif":
                if stack and stack[-1][0] == "eif" and tok == "else":
                    stack.pop()  # expression-if ends after its else-branch expression
                elif not stack or stack[-1][0] not in ("if", "eif"):
                    errs.append(f"{line}: '{tok}' outside if (top={stack[-1] if stack else None})")
            elif tok == "end":
                while stack and stack[-1][0] == "eif":
                    errs.append(f"{line}: expression-if (line {stack[-1][1]}) without else")
                    stack.pop()
                if not stack:
                    errs.append(f"{line}: unmatched 'end'")
                else:
                    top = stack.pop()
                    if top[0] in ("(", "{", "["):
                        errs.append(f"{line}: 'end' closes bracket {top}")
            elif tok in ("wait", "spawn", "delay") and prev not in (".", ":") and prev != "local":
                # deprecated globals used as calls
                pass
        elif kind == "op":
            if tok in ("(", "{", "["):
                stack.append((tok, line))
            elif tok in (")", "}", "]"):
                want = {")": "(", "}": "{", "]": "["}[tok]
                while stack and stack[-1][0] == "eif":
                    stack.pop()
                if not stack or stack[-1][0] != want:
                    errs.append(f"{line}: '{tok}' mismatched (top={stack[-1] if stack else None})")
                else:
                    stack.pop()
        prev2, prev = prev, tok
        if len(errs) > 15:
            break
    for item in stack:
        if item[0] != "eif":
            errs.append(f"EOF: unclosed {item[0]!r} from line {item[1]}")
    # lints
    for i, l in enumerate(src.splitlines(), 1):
        s = l.split("--")[0]
        if re.search(r"(?<![.:\w])(wait|spawn|delay)\s*\(", s):
            errs.append(f"{i}: deprecated global wait/spawn/delay: {l.strip()[:80]}")
        if re.search(r"!=", s):
            errs.append(f"{i}: '!=' is not Lua (use ~=)")
        if re.search(r"(?<![\w.])(continue)\b", s) and False:
            pass
    return errs


def main():
    root = Path(sys.argv[1])
    total = 0
    for p in sorted(root.rglob("*.lua")):
        errs = check(p)
        if errs:
            total += len(errs)
            print(f"== {p.relative_to(root)}")
            for e in errs[:20]:
                print("   ", e)
    print("files:", len(list(root.rglob('*.lua'))), "issues:", total)


if __name__ == "__main__":
    main()
