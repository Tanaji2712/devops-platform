"""Stand-in for the black-box app (NOT the real application). Modes: `api` (default) and `worker`."""
import os, signal, sys, time, threading, random
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

FAIL_RATE = float(os.getenv("FAIL_RATE", "0"))          # bad-release simulation
LATENCY = float(os.getenv("LATENCY_S", "0.01"))
stopping = threading.Event()
counts = {"200": 0, "500": 0}
buckets = [0.05, 0.1, 0.2, 0.4, 0.8, 1.6, float("inf")]
hist = {b: 0 for b in buckets}
total_s = 0.0
lock = threading.Lock()


class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def _send(self, code, body=b"ok", ctype="text/plain"):
        self.send_response(code); self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def do_GET(self):
        global total_s
        if self.path == "/healthz": return self._send(200)
        if self.path == "/readyz": return self._send(503 if stopping.is_set() else 200)
        if self.path == "/metrics":
            with lock:
                out = [f'http_requests_total{{code="{c}"}} {n}' for c, n in counts.items()]
                cum = 0
                for b, n in hist.items():
                    cum += n
                    out.append(f'http_request_duration_seconds_bucket{{le="{"+Inf" if b == float("inf") else b}"}} {cum}')
                out.append(f"http_request_duration_seconds_sum {total_s}")
                out.append(f"http_request_duration_seconds_count {cum}")
            return self._send(200, ("\n".join(out) + "\n").encode())
        t0 = time.time(); time.sleep(LATENCY)
        code = 500 if random.random() < FAIL_RATE else 200
        d = time.time() - t0
        with lock:
            counts[str(code)] += 1; total_s += d
            for b in buckets:
                if d <= b: hist[b] += 1; break
        self._send(code)


def api():
    srv = ThreadingHTTPServer(("0.0.0.0", 8080), H)
    def term(*_):                      # graceful shutdown: fail readiness, drain, then stop
        stopping.set(); threading.Timer(5, srv.shutdown).start()
    signal.signal(signal.SIGTERM, term)
    srv.serve_forever()


def worker():
    import redis
    r = redis.Redis.from_url(os.environ["REDIS_URL"])
    signal.signal(signal.SIGTERM, lambda *_: stopping.set())   # stop pulling; finish the current job
    while not stopping.is_set():
        item = r.brpop("jobs", timeout=2)
        if item:
            time.sleep(float(os.getenv("JOB_SECONDS", "5")))   # simulated job
    print("worker drained, exiting", flush=True)


if __name__ == "__main__":
    worker() if (len(sys.argv) > 1 and sys.argv[1] == "worker") else api()
