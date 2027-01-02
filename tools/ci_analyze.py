#!/usr/bin/env python3
"""تشغيل التحليل الثابت في CI مع إظهار النتائج كتنبيهات GitHub.

`flutter analyze` يعرض أخطاءه في سجل الخطوة فقط؛ وهذه الصفحة قد لا
تكون متاحة دائماً. هنا نحوّل صيغة `--format machine` من dart analyze
إلى أوامر `::error/::warning` فتظهر التنبيهات في واجهة GitHub وواجهة API.

نفس سياسة `flutter analyze --no-fatal-infos --no-fatal-warnings`:
الأخطاء فقط (ERROR) تُسقط الخطوة، والتحذيرات/المعلومات تُعرض فقط.
"""

import os
import subprocess
import sys


def main() -> int:
    proc = subprocess.run(
        # لا نمرّر --no-fatal-*: بعض إصدارات dart analyze لا تقبلها (usage 64)،
        # ونقرر القتل هنا بحسب شدة كل تشخيص فيرجع الكود 1 للأخطاء فقط.
        ["dart", "analyze", "--format", "machine"],
        capture_output=True,
        text=True,
    )

    # صيغة machine: SEVERITY|CODE|FILE|LINE|COL|LENGTH|MESSAGE
    diagnostics = []
    for line in (proc.stdout or "").splitlines():
        parts = line.split("|", 6)
        if len(parts) < 7:
            continue
        severity, code, path, line_no, col, _length, message = parts
        diagnostics.append((severity.strip(), code.strip(), path.strip(),
                            line_no.strip(), col.strip(), message.strip()))

    has_error = False
    summary_path = os.environ.get("GITHUB_STEP_SUMMARY", "")
    summary_lines = []
    for severity, code, path, line_no, col, message in diagnostics:
        if severity == "ERROR":
            level = "error"
            has_error = True
        elif severity == "WARNING":
            level = "warning"
        else:
            level = "notice"
        # أوامر سير العمل: ::level file=...,line=...,col=...::message
        print(f"::{level} file={path},line={line_no},col={col}::{message} [{code}]")
        summary_lines.append(f"- `{severity}` {path}:{line_no}:{col} — {message} [{code}]")

    if summary_path:
        with open(summary_path, "a", encoding="utf-8") as fh:
            fh.write("## Analyze\n\n")
            if summary_lines:
                fh.write("\n".join(summary_lines) + "\n")
            else:
                fh.write("لا توجد ملاحظات تحليل.\n")

    if not diagnostics and proc.returncode not in (0,):
        # فشل غير متوقع في الأداة نفسها: اعرض stderr كما هو.
        sys.stderr.write(proc.stderr or "")
        print(f"::error::dart analyze failed with exit code {proc.returncode}")
        return 1

    return 1 if has_error else 0


if __name__ == "__main__":
    sys.exit(main())
