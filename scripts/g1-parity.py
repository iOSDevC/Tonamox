#!/usr/bin/env python3
"""Parity check of the Swift labelled-classification runner against the frozen G1 script.

  scripts/g1-parity.py --g1-dir DIR --scratch DIR [--real REF,SIDE,...] [--probe]

Runs a byte-identical scratch copy of DIR/g1.py and the Swift runner (the opt-in tests in
Tests/TonamoxServerTests/LabelledClassificationServerTests.swift) against two `tonamox serve --scripted` servers
with a scratch HOME, on a synthetic set written here whose labels are the scripted replies, so valid, correct,
invalid and reasoning answers all occur. Per-item outcomes must be identical; then `g1.py report` and the Swift
report must print the same JSON on the same files, and on scratch copies of the real G1 logs named in --real.

Never reads *.header files in DIR, never writes into DIR and never edits g1.py or g1-set.json. Needs
`swift build --build-tests` first (it runs `.build/debug/tonamox` and `swift test --skip-build`). Exits 1 on any
difference.

g1.py, g1-set.json and the real logs are not published, so this script cannot run from a clone alone."""
import argparse, hashlib, json, os, re, shutil, socket, subprocess, sys, threading, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FROZEN = {"g1.py": "5b908969567ee892", "g1-set.json": "1cb869d346d9d3b8"}
# Fields that must match per job; seconds and the rate-limit wait depend on timing and are compared as totals.
FIELDS = ["task", "gold", "status", "failed", "ignored", "answer", "label", "valid", "correct", "finish",
          "reasoning", "prompt_tokens", "completion_tokens", "run", "i"]
# (side, model, runs): a plain reply (two sides of 2 and 3 runs, the second long enough to meet the per-key
# limit), a reply with usage and no reasoning, and two with reasoning.
SIDES = [("plain", "scripted", 2), ("plain3", "scripted", 3), ("raw", "scripted-raw-think", 1),
         ("gemma", "scripted-gemma", 1), ("reason", "scripted-reasoning", 1)]


def sha16(path):
    return hashlib.sha256(open(path, "rb").read()).hexdigest()[:16]


def normalise(answer):
    # Same as g1.py; only used to build label lists that the scripted replies hit.
    a = (answer or "").strip().lower()
    a = re.sub(r"[*_`#>\"'“”‘’.,;:!?()\[\]{}]", "", a)
    return a.strip()


def free_port():
    while True:
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        if port not in (47830, 47831):
            return port


def start_server(scratch, name):
    home = os.path.join(scratch, "home-" + name)
    os.makedirs(home, exist_ok=True)
    port = free_port()
    env = dict(os.environ, HOME=home, CFFIXED_USER_HOME=home)
    log = open(os.path.join(scratch, f"serve-{name}.log"), "w")
    proc = subprocess.Popen([os.path.join(ROOT, ".build/debug/tonamox"), "serve", "--scripted", "--port", str(port)],
                            stdout=log, stderr=subprocess.STDOUT, env=env, cwd=scratch)
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        text = open(log.name).read()
        found = re.search(r"API key header file \(0600\): (.+)", text)
        if found:
            key_file = found.group(1).strip()
            if not os.path.realpath(key_file).startswith(os.path.realpath(home) + os.sep):
                proc.terminate()
                sys.exit(f"key file outside the scratch HOME: {key_file}")
            return proc, port, key_file
        if proc.poll() is not None:
            sys.exit(f"tonamox serve exited: {text[-500:]}")
        time.sleep(0.2)
    proc.terminate()
    sys.exit("tonamox serve did not start")


def probe_replies(py_dir, port, key_file):
    """One request per scripted model through g1.py's own `one`, to build labels from the real replies."""
    code = ("import json,sys; sys.path.insert(0, sys.argv[1]); import g1\n"
            "auth = g1.header(sys.argv[3]); out = {}\n"
            "defs = {'probe': {'definition': 'x', 'labels': ['x']}}\n"
            "for m in sys.argv[4:]:\n"
            "    out[m] = g1.one(int(sys.argv[2]), auth, m, {'task': 'probe', 'text': 't', 'gold': 'x'}, defs)\n"
            "print(json.dumps(out))")
    models = sorted({model for _, model, _ in SIDES})
    result = subprocess.run([sys.executable, "-I", "-c", code, py_dir, str(port), key_file] + models,
                            capture_output=True, text=True, check=True)
    return json.loads(result.stdout)


def synthetic_set(replies):
    """Three tasks; each scripted label is listed in some tasks and gold for some items, never for all."""
    scripted = sorted({normalise(r.get("answer")) for r in replies.values() if not r.get("failed")})
    tasks = {
        "sentiment": {"definition": "Feeling of the text.", "labels": ["positive", "negative", "neutral"] + scripted},
        "intent": {"definition": "What the writer wants.", "labels": ["question", "request"] + scripted[::2]},
        "shell": {"definition": "What the command does.", "labels": ["safe", "destructive"]},
    }
    golds = {"sentiment": scripted[:4] + ["neutral"] * (4 - len(scripted[:4])),
             "intent": ["question", scripted[-2] if len(scripted) > 1 else "request", scripted[0], "request"],
             "shell": ["safe", "destructive", "safe", "destructive"]}
    items = [{"task": task, "text": f"Synthetic item {n} of {task}.", "gold": golds[task][n]}
             for n in range(4) for task in ("sentiment", "intent", "shell")]
    return {"tasks": tasks, "items": items}


def run_python(py_dir, side, model, runs, port, key_file):
    env = dict(os.environ, G1_MODEL=model)
    subprocess.run([sys.executable, "-I", os.path.join(py_dir, "g1.py"), "run", "py-" + side, str(port), key_file,
                    str(runs)], env=env, check=True)


def run_swift(py_dir, side, model, runs, port, key_file):
    env = dict(os.environ, TONAMOX_G1_PARITY_PORT=str(port), TONAMOX_G1_PARITY_KEY_FILE=key_file,
               TONAMOX_G1_PARITY_SET=os.path.join(py_dir, "g1-set.json"),
               TONAMOX_G1_PARITY_OUT=os.path.join(py_dir, f"g1-sw-{side}.jsonl"),
               TONAMOX_G1_PARITY_SIDE="sw-" + side, TONAMOX_G1_PARITY_MODEL=model,
               TONAMOX_G1_PARITY_RUNS=str(runs))
    subprocess.run(["swift", "test", "--skip-build", "--filter", "parityRunAgainstTonamoxServe"], cwd=ROOT,
                   env=env, check=True, stdout=subprocess.DEVNULL)


def read_jsonl(path):
    meta, warm, jobs, ends = None, None, [], []
    with open(path) as f:  # universal newlines, as g1.py reads
        for line in f:
            e = json.loads(line)
            if "meta" in e:
                meta = e["meta"]
            elif "warmup" in e:
                warm = e["warmup"]
            elif "run_end" in e:
                ends.append(e)
            elif "run" in e:
                jobs.append(e)
    return meta, warm, jobs, ends


def compare_side(py_dir, side):
    _, pw, pj, pe = read_jsonl(os.path.join(py_dir, f"g1-py-{side}.jsonl"))
    _, sw, sj, se = read_jsonl(os.path.join(py_dir, f"g1-sw-{side}.jsonl"))
    diffs = []
    pick = lambda job: {k: job.get(k) for k in FIELDS}
    if pick(pw) != pick(sw):
        diffs.append(("warmup", pick(pw), pick(sw)))
    if len(pj) != len(sj):
        diffs.append(("job count", len(pj), len(sj)))
    for a, b in zip(pj, sj):
        if pick(a) != pick(b):
            diffs.append((f"run {a.get('run')} item {a.get('i')}", pick(a), pick(b)))
    waits = (round(sum(j.get("waited") or 0 for j in pj), 1), round(sum(j.get("waited") or 0 for j in sj), 1))
    if waits[0] != waits[1]:
        diffs.append(("rate-limit wait total", waits[0], waits[1]))
    if [e["run_end"] for e in pe] != [e["run_end"] for e in se]:
        diffs.append(("finished runs", len(pe), len(se)))
    tally = {"jobs": len(pj), "valid": sum(bool(j.get("valid")) for j in pj),
             "correct": sum(bool(j.get("correct")) for j in pj), "reasoning": sum(bool(j.get("reasoning")) for j in pj),
             "failed": sum(bool(j.get("failed")) for j in pj),
             "rate_limited_jobs": sum((j.get("waited") or 0) > 0 for j in pj),
             "tokens_present": sum(j.get("prompt_tokens") is not None for j in pj), "waited": waits[0]}
    return diffs, tally


def report_pair(directory, g1_py, reference, sides, out):
    python = subprocess.run([sys.executable, "-I", g1_py, "report", reference] + sides, cwd=directory,
                            capture_output=True, text=True, check=True)
    env = dict(os.environ, TONAMOX_G1_REPORT_DIR=directory, TONAMOX_G1_REPORT_REFERENCE=reference,
               TONAMOX_G1_REPORT_SIDES=",".join(sides), TONAMOX_G1_REPORT_OUT=out)
    subprocess.run(["swift", "test", "--skip-build", "--filter", "parityReportOverJSONLFiles"], cwd=ROOT, env=env,
                   check=True, stdout=subprocess.DEVNULL)
    return json.loads(python.stdout), json.load(open(out))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--g1-dir", required=True)
    parser.add_argument("--scratch", required=True)
    parser.add_argument("--real", help="REF,SIDE,... : g1-<name>.jsonl files in --g1-dir to cross-feed")
    parser.add_argument("--probe", action="store_true", help="only print each scripted model's reply")
    args = parser.parse_args()
    for name, expected in FROZEN.items():
        if sha16(os.path.join(args.g1_dir, name)) != expected:
            sys.exit(f"{name} is not the frozen file ({expected})")
    py_dir = os.path.join(args.scratch, "g1")
    if os.path.exists(py_dir):
        sys.exit(f"{py_dir} exists; use a fresh --scratch")
    os.makedirs(py_dir)
    shutil.copyfile(os.path.join(args.g1_dir, "g1.py"), os.path.join(py_dir, "g1.py"))
    if sha16(os.path.join(py_dir, "g1.py")) != FROZEN["g1.py"]:
        sys.exit("scratch copy of g1.py differs")
    servers = [start_server(args.scratch, "py"), start_server(args.scratch, "sw")]
    try:
        (_, py_port, py_key), (_, sw_port, sw_key) = servers
        replies = probe_replies(py_dir, py_port, py_key)
        if args.probe:
            print(json.dumps(replies, indent=1, ensure_ascii=False))
            return 0
        json.dump(synthetic_set(replies), open(os.path.join(py_dir, "g1-set.json"), "w"), indent=1)
        # The probe used one request on py only; a minute later both per-key buckets are full again.
        time.sleep(61)
        failures = 0
        for number, (side, model, runs) in enumerate(SIDES):
            # A full per-key bucket at each side's start makes the 429s depend on that side's requests alone,
            # not on how far apart the two runners happened to finish the previous side.
            if number:
                time.sleep(61)
            # Both runners at once, each on its own server, so their rate buckets see the same timing.
            swift = threading.Thread(target=run_swift, args=(py_dir, side, model, runs, sw_port, sw_key))
            swift.start()
            run_python(py_dir, side, model, runs, py_port, py_key)
            swift.join()
            diffs, tally = compare_side(py_dir, side)
            print(f"side {side} ({model}, {runs} runs): {len(diffs)} differences; {json.dumps(tally)}", flush=True)
            for where, a, b in diffs[:10]:
                print(f"  {where}:\n    g1.py {a}\n    swift {b}")
            failures += len(diffs)
        sides = [f"{prefix}-{side}" for side, _, _ in SIDES for prefix in ("py", "sw")]
        python, swift = report_pair(py_dir, os.path.join(py_dir, "g1.py"), sides[0], sides[1:],
                                    os.path.join(args.scratch, "report-synthetic-swift.json"))
        same = python == swift
        print(f"report on synthetic logs: {'identical' if same else 'DIFFERENT'}")
        failures += 0 if same else 1
        if args.real:
            names = args.real.split(",")
            real_dir = os.path.join(args.scratch, "real")
            os.makedirs(real_dir)
            for name in names:
                log = f"g1-{name}.jsonl"
                shutil.copyfile(os.path.join(args.g1_dir, log), os.path.join(real_dir, log))
            shutil.copyfile(os.path.join(py_dir, "g1.py"), os.path.join(real_dir, "g1.py"))
            python, swift = report_pair(real_dir, os.path.join(real_dir, "g1.py"), names[0], names[1:],
                                        os.path.join(args.scratch, "report-real-swift.json"))
            same = python == swift
            print(f"report on copies of the real G1 logs ({args.real}): {'identical' if same else 'DIFFERENT'}")
            failures += 0 if same else 1
        print("PARITY " + ("PASSED" if failures == 0 else f"FAILED ({failures})"))
        return 0 if failures == 0 else 1
    finally:
        for proc, _, _ in servers:
            proc.terminate()
            proc.wait(timeout=10)


if __name__ == "__main__":
    sys.exit(main())
