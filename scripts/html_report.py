"""Turn the functional tests' JUnit XML into a plain HTML page.

Jenkins blocks scripts in published reports, so pytest-html's page shows no results there.
"""
import base64
import html
import pathlib
import sys
import xml.etree.ElementTree as ET

source, target, shots = (pathlib.Path(p) for p in sys.argv[1:4])
suite = next(ET.parse(source).iter("testsuite"))
cases, rows = list(suite.iter("testcase")), []
failed = 0
for case in cases:
    problem = next((case.find(t) for t in ("failure", "error") if case.find(t) is not None), None)
    skipped = case.find("skipped") is not None
    status = "Failed" if problem is not None else "Skipped" if skipped else "Passed"
    failed += problem is not None
    detail = ""
    if problem is not None:
        detail = f"<pre>{html.escape((problem.text or problem.get('message') or '')[-1500:])}</pre>"
        shot = shots / f"{case.get('name')}.png"
        if shot.exists():
            detail += f'<img alt="Browser at the moment of failure" src="data:image/png;base64,{base64.b64encode(shot.read_bytes()).decode()}">'
    rows.append(f'<tr><td>{html.escape(case.get("name"))}{detail}</td><td class="{status}">{status}</td>'
                f'<td>{float(case.get("time", 0)):.2f} s</td></tr>')
target.write_text(f"""<!doctype html><html lang="en"><head><meta charset="utf-8"><title>Functional tests</title></head><body>
<h1>Functional tests (Selenium)</h1>
<p>{len(cases)} tests, {failed} failed. Run at {html.escape(suite.get("timestamp", "")[:19])} UTC.</p>
<table border="1" cellpadding="8" cellspacing="0"><tr><th align="left">Test</th><th>Result</th><th>Time</th></tr>{"".join(rows)}</table>
</body></html>""", encoding="utf-8")
