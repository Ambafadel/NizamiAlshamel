#!/usr/bin/env python3
"""تشغيل اختبارات Flutter في CI مع إظهار الفشل كتنبيهات GitHub.

يستخدم صيغة `--machine` (JSON لكل سطر): نربط أرقام الاختبارات بأسمائها
من أحداث testStart، ونحوّل أحداث error إلى أوامر ::error فتظهر في
صفحة التشغيل وواجهة API، ثم نكتب ملخصاً إلى GITHUB_STEP_SUMMARY.
الخروج يكون 1 عند أي فشل/خطأ، كسلوك `flutter test` الأصلي.
"""

import json
import os
import subprocess
import sys


def main() -> int:
    proc = subprocess.Popen(
        ["flutter", "test", "--machine"],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )

    names = {}
    failures = []
    passed = 0
    failed = 0
    assert proc.stdout is not None
    for line in proc.stdout:
        line = line.strip()
        if not line.startswith("{"):
            print(line)
            continue
        try:
            event = json.loads(line)
        except json.JSONDecodeError:
            print(line)
            continue
        etype = event.get("type")
        if etype == "testStart":
            test = event.get("test") or {}
            if test.get("id") is not None:
                names[test["id"]] = test.get("name", "?")
        elif etype == "error":
            test_id = event.get("testID")
            name = names.get(test_id, f"test {test_id}")
            err = (event.get("error") or "").strip()
            stack = (event.get("stackTrace") or "").strip()
            first = err.splitlines()[0] if err else "test error"
            failures.append((name, first, stack))
            print(f"::error title={name}::{first}", flush=True)
            if err:
                print(err, flush=True)
        elif etype == "testDone" and not event.get("hidden"):
            result = event.get("result")
            if result == "success":
                passed += 1
            elif result in ("failure", "error"):
                failed += 1
        print(line, flush=True) if etype not in ("testStart", "testDone", "group", "suite") else None

    code = proc.wait()
    if failed == 0 and failures:
        failed = len(failures)

    summary_path = os.environ.get("GITHUB_STEP_SUMMARY", "")
    if summary_path:
        with open(summary_path, "a", encoding="utf-8") as fh:
            fh.write(f"## Tests\n\n- ناجحة: {passed} — فاشلة: {failed}\n")
            for name, first, stack in failures:
                fh.write(f"\n### ❌ {name}\n\n```\n{first}\n{stack[:2000]}\n```\n")

    if code != 0:
        return code
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
