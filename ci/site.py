"""A pretend yard for the robot test: a new truck every 40 seconds. Writes when it was asked and when a truck came."""
import json, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

log, begun = open(sys.argv[1], "a", buffering=1), time.time()
come = 0

class Site(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def do_GET(self):
        global come
        n = int((time.time() - begun) / 40)
        if n != come:
            come = n
            log.write(f"{begun + n * 40:.2f} truck {n}\n")
        log.write(f"{time.time():.2f} asked {self.path.split('?')[0]}\n")
        if self.path.startswith("/live-status"):
            body = json.dumps({"scope": "demo", "revision": f"r{n}"})
        elif self.path == "/gate":
            rows = "".join(f'<tr><td data-column="vehicle">Bogura Ta {i:04}<span class="cell-secondary">GE-{i:04}</span></td><td data-column="state">আলু নামানোর অপেক্ষায়<span class="cell-secondary">আলু জমা দিতে এসেছে</span></td>'
                           f'<td data-column="arrival">২০২৬-১২-২৫<span class="cell-secondary">৯:০৫ পূর্বাহ্ণ</span></td></tr>' for i in range(1, n + 4))
            body = (f'<section class="panel gate-yard"><span class="yard-totals"><strong>{n + 3}</strong><strong>{n + 3}</strong><strong>0</strong></span></div>'
                    f'<a href="?yard=waiting"><strong>{n + 3}</strong></a><a href="?yard=working"><strong>0</strong></a><a href="?yard=ready"><strong>0</strong></a><tbody>{rows}</tbody></section>')
        else:
            body = ('<strong class="dash-kpi-value">১,২৩,৪৫৬ <small>x</small></strong><span class="dash-today-icon is-in"></span><strong>১,২৫০</strong>'
                    '<span class="dash-today-icon is-out"></span><strong>৪৮০</strong>')
        data = body.encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

ThreadingHTTPServer(("127.0.0.1", 8955), Site).serve_forever()
