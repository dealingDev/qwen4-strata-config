# Agent-style bench: long prompts (10k/24k/40k/80k targets), 128-token answers, medians of RUNS.
# Parameterized copy: same argv interface as the original, plus corpus path and output dir.
#
# Usage:
#   python bench_both.py [BASE] [RUNS] [TAG] [CORPUS] [OUTDIR]
#     BASE   server base URL without /v1   (default http://127.0.0.1:8081)
#     RUNS   runs per target, median taken (default 3)
#     TAG    results file tag              (default "strata")
#     CORPUS corpus text file              (default corpus.txt next to this script; build_corpus.py makes it)
#     OUTDIR results directory             (default: this script's directory)
#
# WARNING: writes bench_results_<TAG>.json and OVERWRITES it on every run.
# Use your own TAG (e.g. strata-mybox) so you do not overwrite the shipped measurements.
# API key: STRATA_API_KEY env var, default 'local' (local placeholder, not a secret).
# Never run two engines (Strata + llama.cpp) at the same time.
import json, time, statistics, urllib.request, uuid, sys, os

BASE = sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:8081"
RUNS = int(sys.argv[2]) if len(sys.argv) > 2 else 3
TAG = sys.argv[3] if len(sys.argv) > 3 else "strata"
HERE = os.path.dirname(os.path.abspath(__file__))
CORPUS = sys.argv[4] if len(sys.argv) > 4 else os.path.join(HERE, "corpus.txt")
OUTDIR = sys.argv[5] if len(sys.argv) > 5 else HERE
OUT = os.path.join(OUTDIR, "bench_results_" + TAG + ".json")
API_KEY = os.environ.get("STRATA_API_KEY", "local")

if not os.path.isfile(CORPUS):
    sys.exit("corpus not found: " + CORPUS + "  (run build_corpus.py first)")
raw = open(CORPUS, encoding="utf-8").read()
H = {"Authorization": "Bearer " + API_KEY, "Content-Type": "application/json"}
mid = json.load(urllib.request.urlopen(urllib.request.Request(BASE + "/v1/models", headers=H), timeout=10))["data"][0]["id"]
print("model:", mid, "| corpus chars:", len(raw))
results = []
ratio = 2.6
f2 = lambda x, n=1: ("n/a" if x is None else round(x, n))
for target in (10000, 24000, 40000, 80000):
    need = int(target * ratio) + 200
    if len(raw) < need:
        print(f"target {target}: SKIP (corpus {len(raw)} < {need})"); continue
    runs = []
    for r in range(RUNS):
        s = f"bench-{uuid.uuid4().hex} d{target} r{r}\n" + raw[:need]
        body = {"model": mid, "messages": [{"role": "user", "content": s}], "max_tokens": 128,
                "temperature": 0, "reasoning_effort": "off", "stream": True,
                "stream_options": {"include_usage": True}}
        rq = urllib.request.Request(BASE + "/v1/chat/completions", data=json.dumps(body).encode("utf-8"), headers=H, method="POST")
        t0 = time.time(); first = None; last = None; usage = None; rea = False; err = None
        try:
            with urllib.request.urlopen(rq, timeout=900) as resp:
                for line in resp:
                    line = line.strip()
                    if not line.startswith(b"data:"): continue
                    pl = line[5:].strip()
                    if pl == b"[DONE]": break
                    d = json.loads(pl)
                    if d.get("usage"): usage = d["usage"]
                    ch = d.get("choices") or []
                    if ch:
                        dl = ch[0].get("delta") or {}
                        if dl.get("reasoning_content"): rea = True
                        if dl.get("content"):
                            now = time.time()
                            if first is None: first = now
                            last = now
        except Exception as e:
            err = str(e)
        pt = (usage or {}).get("prompt_tokens"); ct = (usage or {}).get("completion_tokens")
        if pt: ratio = need / pt
        ttft = (first - t0) if first else None
        dec = (ct - 1) / (last - first) if (ct and ct > 1 and first and last and last > first) else None
        pre = pt / ttft if (pt and ttft) else None
        runs.append(dict(target=target, run=r, pt=pt, ct=ct, ttft=ttft, prefill=pre, decode=dec, reasoning=rea, error=err))
        print(f"  d{target} r{r}: pt={pt} ct={ct} ttft={f2(ttft,2)} prefill~{f2(pre,0)} decode~{f2(dec)} reasoning={rea} err={err}")
    ok = [x for x in runs if x["ttft"] and x["decode"]]
    if ok:
        def med(k):
            vals = [x[k] for x in ok if x[k] is not None]
            return statistics.median(vals) if vals else None
        print(f"target {target}: MEDIAN ttft={f2(med('ttft'),2)} prefill~{f2(med('prefill'),0)} decode~{f2(med('decode'))} (ok {len(ok)}/{RUNS})")
    results += runs
    json.dump(results, open(OUT, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
print("saved:", OUT)
