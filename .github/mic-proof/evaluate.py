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

def value(scenario, variant, selection, key):
    return find(scenario, variant, "meter", selection).get(key)

def below(v, limit):
    return v is not None and v < limit

# B: default 16ch, selected 2ch. Levels: main and "no selection" record the silent default, the fix records the selected mic.
b_ok = (below(value("B", "main", "selected", "peak"), 0.01)
        and (value("B", "fixed", "selected", "peak") or 0) > 0.05
        and below(value("B", "fixed", "none", "peak"), 0.01))
lines.append(f"- Scenario B (selection): {'PASS' if b_ok else 'FAIL'} (main meter with selection < 0.01, fixed meter with selection > 0.05, fixed meter without selection < 0.01)")

# A: selected 16ch runs at a different sample rate from the default. Checks buffer flow, not level:
# `say` lands on channel 3 of the 16ch device and a 2-channel client reads channels 1-2.
a_ok = (below(value("A", "selection-only", "selected", "updates"), 1)
        and (value("A", "fixed", "selected", "updates") or 0) >= 10
        and below(value("A", "fixed", "none", "peak"), 0.01))
lines.append(f"- Scenario A (sample rate): {'PASS' if a_ok else 'FAIL'} (selection forwarded without the rate fix: 0 meter updates; with the fix: >= 10 updates; fixed meter without selection < 0.01). Levels on the 16ch input are not checked: `say` lands on its channel 3.")
ok = a_ok and b_ok
text = "\n".join(lines)
print(text)
summary = os.environ.get("GITHUB_STEP_SUMMARY")
if summary:
    open(summary, "a").write(text + "\n")
sys.exit(0 if ok else 1)
