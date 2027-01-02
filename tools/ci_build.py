#!/usr/bin/env python3
"""تشغيل أمر بناء Flutter في CI مع إظهار سبب الفشل كتنبيهات GitHub.

مخرجات `flutter build` الطويلة (خصوصاً أخطاء Gradle/Kotlin) تظهر عادة
في سجل الخطوة فقط. هنا نلتقط الخرج، وعند الفشل نحوّل الأسطر ذات الصلة
(FAILURE / What went wrong / error: / e: ...) إلى أوامر ::error فتظهر
في صفحة التشغيل وواجهة API، ونكتب ذيل السجل إلى GITHUB_STEP_SUMMARY.
الاستخدام: python3 tools/ci_build.py flutter build apk --release ...
"""

import os
import re
import subprocess
import sys

PATTERN = re.compile(
    r"(FAILURE:|What went wrong|Execution failed|BUILD FAILED|error:|e:\s|"
    r"Unresolved reference|Type mismatch|Cannot access|Duplicate class|"
    r"Could not|failed to|Manifest merger|Compilation failed)",
    re.IGNORECASE,
)


def main() -> int:
    if len(sys.argv) < 2:
        print("usage: ci_build.py <command> [args...]", file=sys.stderr)
        return 2
    proc = subprocess.Popen(
        sys.argv[1:],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    lines = []
    assert proc.stdout is not None
    for line in proc.stdout:
        sys.stdout.write(line)
        lines.append(line.rstrip("\n"))
    code = proc.wait()
    if code == 0:
        return 0

    # أسطر ذات صلة مع سياق سطر واحد قبل/بعد، بحد أقصى معقول للتنبيهات.
    picked = []
    seen = set()
    for i, line in enumerate(lines):
        if PATTERN.search(line):
            for j in range(max(0, i - 1), min(len(lines), i + 3)):
                if j not in seen:
                    seen.add(j)
                    picked.append(lines[j])
    if not picked:
        picked = lines[-40:]

    for line in picked[:80]:
        msg = line.strip()[:250]
        if msg:
            print(f"::error::{msg}", flush=True)

    summary_path = os.environ.get("GITHUB_STEP_SUMMARY", "")
    if summary_path:
        start = next(
            (i for i, l in enumerate(lines) if "FAILURE:" in l), max(0, len(lines) - 200)
        )
        with open(summary_path, "a", encoding="utf-8") as fh:
            fh.write("## Build log (tail)\n\n```\n")
            fh.write("\n".join(lines[start:start + 250])[-12000:])
            fh.write("\n```\n")
    return code


if __name__ == "__main__":
    sys.exit(main())
