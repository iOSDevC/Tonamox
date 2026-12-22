#!/usr/bin/env bash
# Process-level check of a built tonamox-mcp: scripted modern and legacy sessions (every stdout line is JSON and
# the first stdout byte belongs to the first response), one call per tool on generated fixtures, a refused path,
# the seatbelt (sandbox_check on the running process), the dataless I/O policy main applies, SIGTERM, a client that
# stops reading, missing or protected --root, EPIPE, and cold start to the first server/discover reply (five runs,
# median). Not part of `swift test`.
#
# usage: scripts/mcp-session-check.sh <path to tonamox-mcp> [runs]
set -euo pipefail

BINARY="${1:?usage: scripts/mcp-session-check.sh <path to tonamox-mcp> [runs]}"
RUNS="${2:-5}"
FIXTURE_PARENT="$(mktemp -d)"
FIXTURE="$FIXTURE_PARENT/mcp fixture root"
mkdir -p "$FIXTURE"
trap 'rm -rf "$FIXTURE_PARENT"' EXIT

python3 -I - "$BINARY" "$FIXTURE" "$RUNS" <<'PY'
import json, os, statistics, subprocess, sys, threading, time

binary, root, runs = sys.argv[1], sys.argv[2], int(sys.argv[3])
META = {"io.modelcontextprotocol/protocolVersion": "2026-07-28",
        "io.modelcontextprotocol/clientCapabilities": {}}
failures = []

def check(condition, label):
    print(("ok   " if condition else "FAIL ") + label)
    if not condition:
        failures.append(label)

def session(messages):
    lines = "".join(json.dumps(m) + "\n" for m in messages).encode()
    done = subprocess.run([binary, "--root", root], input=lines, capture_output=True, timeout=30)
    return done.returncode, done.stdout

def all_json(stdout):
    try:
        return [json.loads(line) for line in stdout.decode().splitlines()]
    except ValueError:
        return None

code, out = session([
    {"jsonrpc": "2.0", "id": 1, "method": "server/discover", "params": {"_meta": META}},
    {"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {"_meta": META}},
    {"jsonrpc": "2.0", "id": 3, "method": "ping"},
])
replies = all_json(out)
check(code == 0, "modern session exits 0 on stdin EOF")
check(out[:1] == b"{" and replies is not None and replies[0].get("id") == 1,
      "modern: first stdout byte starts the first response")
check(replies is not None and [r.get("id") for r in replies] == [1, 2, 3], "modern: every stdout line is JSON, in order")
check(replies is not None and all(r["result"].get("resultType") == "complete" for r in replies[:2]),
      "modern: results carry resultType")

code, out = session([
    {"jsonrpc": "2.0", "id": 1, "method": "initialize",
     "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "check", "version": "0"}}},
    {"jsonrpc": "2.0", "method": "notifications/initialized"},
    {"jsonrpc": "2.0", "id": 2, "method": "tools/list"},
    {"jsonrpc": "2.0", "id": 3, "method": "ping"},
])
replies = all_json(out)
check(code == 0 and out[:1] == b"{", "legacy session exits 0, first byte is a response")
check(replies is not None and replies[0]["result"].get("protocolVersion") == "2025-06-18"
      and [r.get("id") for r in replies] == [1, 2, 3], "legacy: handshake, tools/list and ping answered")

missing = subprocess.run([binary], capture_output=True, timeout=30)
check(missing.returncode == 2 and missing.stdout == b"" and b"usage" in missing.stderr,
      "missing --root exits 2, reason on stderr, nothing on stdout")

reader, writer = os.pipe()
proc = subprocess.Popen([binary, "--root", root], stdin=subprocess.PIPE, stdout=writer, stderr=subprocess.DEVNULL)
os.close(writer)
os.close(reader)
proc.stdin.write(b'{"jsonrpc":"2.0","id":1,"method":"ping"}\n')
proc.stdin.flush()
check(proc.wait(timeout=30) == 0, "EPIPE on stdout ends the process cleanly (exit 0, no SIGPIPE)")

import signal
def started():
    return subprocess.Popen([binary, "--root", root], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE)

proc = started()
proc.stdin.write(b'{"jsonrpc":"2.0","id":1,"method":"ping"}\n')
proc.stdin.flush()
first = proc.stdout.readline()
proc.send_signal(signal.SIGTERM)
code = proc.wait(timeout=10)
rest, err = proc.stdout.read(), proc.stderr.read()
check(json.loads(first).get("id") == 1 and code == 0 and rest == b"" and b"stopped (terminated)" in err,
      "SIGTERM: exit 0, nothing more on stdout, stopped (terminated)")
check(b"dataless files refused" in err, "main applied the dataless I/O policy (getiopolicy_np in the process)")

listing = (json.dumps({"jsonrpc": "2.0", "id": 1, "method": "tools/list", "params": {"_meta": META}}) + "\n").encode()
proc = started()
proc.stdin.write(listing * 40)
proc.stdin.close()
try:
    code = proc.wait(timeout=8)
except subprocess.TimeoutExpired:
    proc.kill()
    code = None
check(code == 0, "client that stops reading and closes stdin: exit 0 within 8 s")

proc = started()
def write_flood(pipe):
    try:
        pipe.write(listing * 2000)
    except OSError:
        pass
flood = threading.Thread(target=write_flood, args=(proc.stdin,), daemon=True)
flood.start()
time.sleep(1)
proc.send_signal(signal.SIGTERM)
try:
    code = proc.wait(timeout=8)
except subprocess.TimeoutExpired:
    proc.kill()
    code = None
check(code == 0, "flooding client that never reads: SIGTERM still exits 0 within 8 s")

for refused in ["/", os.path.expanduser("~")]:
    done = subprocess.run([binary, "--root", refused], capture_output=True, timeout=30)
    check(done.returncode == 2 and done.stdout == b"" and b"refused" in done.stderr,
          "protected --root exits 2 with the reason on stderr")

# Fixtures: a text pair, a GGUF header, a blank PNG and a one-page blank PDF, all generated here.
import struct, zlib
def write(name, data):
    with open(os.path.join(root, name), "wb") as handle:
        handle.write(data)
write("bread.txt", b"how to bake bread at home")
write("market.txt", b"stock market news today")
key, value = b"general.architecture", b"llama"
write("tiny.gguf", b"GGUF" + struct.pack("<IQQ", 3, 0, 1) + struct.pack("<Q", len(key)) + key
      + struct.pack("<IQ", 8, len(value)) + value)
def chunk(kind, payload):
    return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", zlib.crc32(kind + payload) & 0xFFFFFFFF)
write("blank.png", b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 64, 64, 8, 0, 0, 0, 0))
      + chunk(b"IDAT", zlib.compress(b"\xff" * (65 * 64))) + chunk(b"IEND", b""))
objects = [b"<< /Type /Catalog /Pages 2 0 R >>", b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
           b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] >>"]
pdf, offsets = b"%PDF-1.4\n", []
for number, body in enumerate(objects, 1):
    offsets.append(len(pdf))
    pdf += b"%d 0 obj\n" % number + body + b"\nendobj\n"
xref = len(pdf)
pdf += b"xref\n0 4\n0000000000 65535 f \n" + b"".join(b"%010d 00000 n \n" % o for o in offsets)
pdf += b"trailer\n<< /Size 4 /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % xref
write("blank.pdf", pdf)

def call(request_id, name, arguments):
    return {"jsonrpc": "2.0", "id": request_id, "method": "tools/call",
            "params": {"name": name, "arguments": arguments, "_meta": META}}

calls = [call(1, "ocr", {"path": "blank.png"}), call(2, "document_text", {"path": "blank.pdf"}),
         call(3, "text_similarity", {"query": "bake bread", "path": "."}),
         call(4, "models_check", {"path": "tiny.gguf", "device": "mac-32gb"}),
         call(5, "ocr", {"path": "../outside.png"}),
         {"jsonrpc": "2.0", "id": 6, "method": "tools/list", "params": {"_meta": META}}]
proc = subprocess.Popen([binary, "--root", root], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                        stderr=subprocess.DEVNULL)
proc.stdin.write("".join(json.dumps(m) + "\n" for m in calls).encode())
proc.stdin.flush()
replies = {}
for _ in calls:
    reply = json.loads(proc.stdout.readline())
    replies[reply["id"]] = reply

import ctypes
sandbox = ctypes.CDLL("/usr/lib/libSystem.B.dylib")
sandbox.sandbox_check.restype = ctypes.c_int
sandbox.sandbox_check.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_int]
check(sandbox.sandbox_check(proc.pid, None, 0) == 1, "seatbelt: the running server is sandboxed")
check(sandbox.sandbox_check(proc.pid, b"network-outbound", 0) != 0, "seatbelt: network-outbound is denied")
proc.stdin.close()
check(proc.wait(timeout=30) == 0, "tool session exits 0 on stdin EOF")

def text(request_id):
    return replies[request_id]["result"]["content"][0]["text"]
check([t["name"] for t in replies[6]["result"]["tools"]] == ["ocr", "document_text", "text_similarity",
                                                             "models_check"], "tools/list: the four tools in order")
for request_id, label in [(1, "ocr png"), (2, "document_text pdf"), (3, "text_similarity"), (4, "models_check")]:
    result = replies[request_id]["result"]
    check(not result["isError"] and text(request_id).startswith("Text extracted from local files.")
          and "<untrusted-file-content-" in text(request_id), f"{label}: framed result")
check('path="bread.txt"' in text(3) and text(3).index('path="bread.txt"') < text(3).index('path="market.txt"'),
      "text_similarity: closer file ranked first")
check("verdict: importable" in text(4) and "architecture: llama" in text(4), "models_check: synthetic header")
check(replies[5]["result"]["isError"] and "../outside.png" not in text(5), "refused path: isError without echo")

discover = (json.dumps({"jsonrpc": "2.0", "id": 1, "method": "server/discover", "params": {"_meta": META}}) + "\n").encode()
timings = []
for _ in range(runs):
    start = time.perf_counter()
    proc = subprocess.Popen([binary, "--root", root], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.DEVNULL)
    proc.stdin.write(discover)
    proc.stdin.flush()
    first = proc.stdout.readline()
    timings.append(time.perf_counter() - start)
    proc.stdin.close()
    proc.wait(timeout=30)
    check(json.loads(first).get("id") == 1, "cold start run answered")
print("cold start seconds: " + ", ".join(f"{t:.3f}" for t in timings))
print(f"cold start median: {statistics.median(timings):.3f} s")
sys.exit(1 if failures else 0)
PY
