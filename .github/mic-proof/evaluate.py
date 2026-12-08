import json, os, sys

rows = [json.loads(line) for line in open(sys.argv[1]) if line.strip()]
def find(variant, check, selection):
    for r in rows:
        if r.get("variant") == variant and r.get("check") == check and r.get("selection") == selection:
            return r
    return {}

lines = ["## Selected microphone proof (openclaw#206060)", "",
         "Default input: BlackHole 2ch (silent). Selected input: BlackHole 16ch (`say` speaks only into it).", ""]
for r in rows:
    if r.get("check") == "environment":
        lines.append(f"- `{r['variant']}` environment: micAuth={r['micAuth']} default={r['defaultInput']} selected={r['selected']} selectedAlive={r['selectedAlive']}")
lines += ["", "| build | path | selection | peak | updates/buffers | transcript / error |", "|---|---|---|---|---|---|"]
for r in rows:
    if r.get("check") in ("meter", "speech"):
        peak = r.get("peak", r.get("peakRMS", ""))
        count = r.get("updates", r.get("buffers", ""))
        note = r.get("error") or r.get("transcript", "")
        lines.append(f"| {r['variant']} | {r['check']} | {r['selection']} | {peak if peak == '' else round(peak, 4)} | {count} | {note} |")

main_sel = find("main", "meter", "selected").get("peak")
fixed_sel = find("fixed", "meter", "selected").get("peak")
fixed_none = find("fixed", "meter", "none").get("peak")
verdict = (main_sel is not None and fixed_sel is not None and fixed_none is not None
           and main_sel < 0.01 and fixed_sel > 0.05 and fixed_none < 0.01)
lines += ["", f"**Verdict:** {'PASS' if verdict else 'FAIL'} (main meter with selection < 0.01, fixed meter with selection > 0.05, fixed meter without selection < 0.01)"]
text = "\n".join(lines)
print(text)
summary = os.environ.get("GITHUB_STEP_SUMMARY")
if summary:
    open(summary, "a").write(text + "\n")
sys.exit(0 if verdict else 1)
