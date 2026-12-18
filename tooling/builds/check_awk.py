#!/usr/bin/env python3
"""Flag awk code that busybox 1.23.2 (the car's awk) mis-parses as a call to an undefined function.

busybox 1.23.2 editors/awk.c:1173-1179: where an operand is expected, a NAME followed by optional spaces and "("
becomes TC_FUNCTION. So `T = T (x ? a : b)` (concatenation) is a call to function T -> "Call to undefined function".
Names defined with `function NAME(` in the same program, builtins and keywords are fine.

usage: check_awk.py FILE...    (shell scripts; every single-quoted program after an `awk` word is checked)
Also run by ndgbuild.py assemble on every shipped .sh.
exit 1 if anything is flagged.
"""
import re, sys

OK = set("""if while for in return else do print printf getline function func delete exit next nextfile
split sub gsub index length substr sprintf match int tolower toupper sin cos log exp sqrt rand srand system
close atan2 fflush and or xor compl lshift rshift strftime systime mktime BEGIN END""".split())


def programs(src):
    """yield (line_no, program_text) for each awk invocation's single-quoted program"""
    for m in re.finditer(r"(?<![\w./-])awk\b", src):
        i = m.end()
        while True:
            while i < len(src) and src[i] in " \t\\\n":
                i += 1
            if src.startswith("-F'", i) or src.startswith("-v", i) or src.startswith("-F", i):
                # skip one option word (may contain a quoted part)
                j = i
                while j < len(src) and src[j] not in " \t\n":
                    if src[j] == "'":
                        j = src.index("'", j + 1)
                    j += 1
                i = j
                continue
            break
        if i >= len(src) or src[i] != "'":
            continue
        j, buf = i + 1, []
        while j < len(src):
            if src.startswith("'\"'\"'", j):
                buf.append("'"); j += 5; continue
            if src[j] == "'":
                break
            buf.append(src[j]); j += 1
        yield src[:i].count("\n") + 1, "".join(buf)


def strip(code):
    code = re.sub(r'"(?:[^"\\\n]|\\.)*"', '""', code)
    out = []
    for ln in code.split("\n"):
        # regex literals: a / after an operator, ( , ~ or line start
        ln = re.sub(r'(^|[(,~!&|=]\s*)/(?:[^/\\\n]|\\.)+/', r'\1//', ln)
        out.append(re.sub(r"#.*$", "", ln))
    return out


bad = 0
for f in sys.argv[1:]:
    src = open(f, encoding="utf-8", errors="replace").read()
    for mm in re.finditer(r"(?<![\w./-])awk\b[^\n|;&]*?\s-f\s", src):   # busybox 1.23.2: `awk -f FILE` always crashes
        bad += 1
        print("%s:%d: busybox 1.23 'awk -f FILE' crashes (free(): invalid pointer); use an inline program" % (f, src[:mm.start()].count("\n") + 1))
    for base, prog in programs(src):
        lines = strip(prog)
        defined = set(re.findall(r"\bfunc(?:tion)?\s+([A-Za-z_]\w*)", "\n".join(lines)))
        for k, ln in enumerate(lines):
            for mm in re.finditer(r"(?<![\w$])([A-Za-z_]\w*)\s*\(", ln):
                n = mm.group(1)
                if n in OK or n in defined:
                    continue
                if re.search(r"\bfunc(?:tion)?\s+$", ln[:mm.start()]):
                    continue
                bad += 1
                print("%s:%d: busybox 1.23 reads '%s (' as a call to undefined function %s" % (f, base + k, n, n))
sys.exit(1 if bad else 0)
