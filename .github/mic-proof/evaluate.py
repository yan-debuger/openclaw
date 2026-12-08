import json, os, sys

rows = [json.loads(line) for line in open(sys.argv[1]) if line.strip()]
def find(scenario, variant, check, selection):
    for r in rows:
        if (r.get("scenario"), r.get("variant"), r.get("check"), r.get("selection")) == (scenario, variant, check, selection):
            return r
    return {}

lines = ["## Selected microphone proof (openclaw#206060)", "",
         "Two BlackHole virtual inputs on a disposable hosted Mac. `say` speaks only into the selected input; the system default stays silent.",
         "- Scenario A: default BlackHole 2ch, selected BlackHole 16ch.",
         "- Scenario B: default BlackHole 16ch, selected BlackHole 2ch.", ""]
for r in rows:
    if r.get("check") == "environment":
        lines.append(f"- {r['scenario']} `{r['variant']}`: micAuth={r['micAuth']} default={r['defaultInput']} selected={r['selected']} selectedAlive={r['selectedAlive']}")
lines += ["", "| scenario | build | path | selection passed | peak | updates/buffers | transcript / error |", "|---|---|---|---|---|---|---|"]
for r in rows:
    if r.get("check") in ("meter", "speech"):
        peak = r.get("peak", r.get("peakRMS", ""))
        count = r.get("updates", r.get("buffers", ""))
        note = r.get("error") or r.get("transcript", "")
        sel = "selected mic" if r["selection"] == "selected" else "none"
        lines.append(f"| {r['scenario']} | {r['variant']} | {r['check']} | {sel} | {peak if peak == '' else round(peak, 4)} | {count} | {note} |")

ok = True
for scenario in ("A", "B"):
    main_sel = find(scenario, "main", "meter", "selected").get("peak")
    fixed_sel = find(scenario, "fixed", "meter", "selected").get("peak")
    fixed_none = find(scenario, "fixed", "meter", "none").get("peak")
    passed = (None not in (main_sel, fixed_sel, fixed_none)
              and main_sel < 0.01 and fixed_sel > 0.05 and fixed_none < 0.01)
    ok = ok and passed
    lines.append(f"- Scenario {scenario}: {'PASS' if passed else 'FAIL'} (main meter with selection < 0.01, fixed meter with selection > 0.05, fixed meter without selection < 0.01)")
text = "\n".join(lines)
print(text)
summary = os.environ.get("GITHUB_STEP_SUMMARY")
if summary:
    open(summary, "a").write(text + "\n")
sys.exit(0 if ok else 1)
