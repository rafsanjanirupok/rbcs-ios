"""A pretend website for the robot test: made-up names and numbers, a new truck every 40 seconds.
Writes down when it was asked and when a truck came."""
import json, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

log, begun = open(sys.argv[1], "a", buffering=1), time.time()
come = 0
bn = lambda x: str(x).translate(str.maketrans("0123456789", "০১২৩৪৫৬৭৮৯"))

icons = {
    "gate": '<path d="M3 21V9l9-6 9 6v12M8 21v-8h8v8"/>', "in": '<path d="M12 3v12M7 10l5 5 5-5M4 21h16"/>', "out": '<path d="M12 15V3M7 8l5-5 5 5M4 21h16"/>',
    "wallet": '<rect x="3" y="6" width="18" height="13" rx="3"/><circle cx="16" cy="12.5" r="1"/>', "people": '<circle cx="12" cy="8" r="4"/><path d="M4 21a8 8 0 0 1 16 0"/>',
    "truck": '<path d="M2 6h12v11H2zM14 10h4l4 4v3h-8"/><circle cx="7" cy="18" r="2"/><circle cx="18" cy="18" r="2"/>', "layers": '<path d="M12 3l9 5-9 5-9-5zM3 13l9 5 9-5"/>',
    "chart": '<path d="M4 20V10M10 20V4M16 20v-8M21 20H3"/>', "bolt": '<path d="M13 2L4 14h7l-1 8 9-12h-7z"/>', "list": '<path d="M8 6h13M8 12h13M8 18h13M3 6h1M3 12h1M3 18h1"/>'}
menu = [("Home", "হোম", "home", "layers", [("/dashboard", "এক নজরে", "Dashboard"), ("/work", "আমার কাজ", "My work")]),
        ("Gate", "গেট ও আলু জমা", "gate", "gate", [("/gate", "গেট এন্ট্রি", "Gate entry"), ("/inward", "আলু জমা", "Receiving")]),
        ("Delivery", "আলু খালাস (DO)", "delivery", "truck", [("/outward", "খালাসের আদেশ", "Delivery orders")]),
        ("Stock", "মজুত ও পকেট", "stock", "layers", [("/lots", "এসআর ও মজুত", "SR and stock"), ("/storage", "মজুতের অবস্থান", "Storage map")]),
        ("Billing", "বিল ও আদায়", "billing", "wallet", [("/customers", "গ্রাহক", "Customers"), ("/invoices", "বিলের খাতা", "Bills")]),
        ("Power", "বিদ্যুৎ ও জ্বালানি", "energy", "bolt", [("/meter-readings", "মিটার রিডিং", "Meter readings")]),
        ("Reports", "প্রতিবেদন", "reports", "chart", [("/daily-report", "দৈনিক প্রতিবেদন", "Daily report")])]
shell = {"name": "নমুনা মালিক", "company": "নমুনা হিমাগার", "unit": {"id": 1, "code": "CS-1"}, "season": {"id": 1, "title": "নমুনা মৌসুম ২০২৬ · আলু সংরক্ষণের পুরো বছর"},
         "units": [{"id": 1, "title": "নমুনা হিমাগার", "detail": "CS-1", "on": True}],
         "seasons": [{"id": 1, "title": "নমুনা মৌসুম ২০২৬ · আলু সংরক্ষণের পুরো বছর", "detail": "২০২৬", "on": True}, {"id": 2, "title": "নমুনা মৌসুম ২০২৫", "detail": "২০২৫", "on": False}], "home": "/dashboard",
         "groups": [{"id": g, "title": t, "area": a, "icon": i, "items": [{"path": p, "title": n, "icon": i, "find": n + " " + e + " " + t} for p, n, e in items]} for g, t, a, i, items in menu], "icons": icons}
who = ["নমুনা ট্রেডার্স", "উদাহরণ এন্টারপ্রাইজ", "পরীক্ষা বীজ ভাণ্ডার", "প্রশিক্ষণ কৃষি ঘর"]

def field(n, l, ty="text", **k): return {"n": n, "l": l, "ty": ty, **k}
choices = [["", "বেছে নিন"]] + [[str(i), w] for i, w in enumerate(who, 1)]
gate_form = {"k": "form", "id": "form-gate", "title": "নতুন গেট এন্ট্রি", "to": "/gate", "main": True, "h": [["_csrf", "x"], ["idempotency_key", "1"]], "buttons": [{"l": "গেট এন্ট্রি করুন", "main": True}], "fields": [
    field("visit_type", "আসার উদ্দেশ্য", "select", r=True, v="receiving", o=[["receiving", "আলু জমা দিতে এসেছে"], ["visit", "দেখা করতে এসেছেন"]]), field("customer_id", "গ্রাহক", "select", o=choices, v=""),
    field("entry_date", "তারিখ", "date", r=True, v="2026-12-25"), field("arrival_time", "গাড়ি আসার সময়", "time", v="09:05"), field("vehicle_number", "গাড়ির নম্বর", r=True, id=True), field("driver_name", "চালকের নাম"),
    field("estimated_sacks", "আনুমানিক বস্তা", "number", visitHide=True, help="গাড়ি দেখে আন্দাজে লিখুন।"), {"ty": "section", "l": "গাড়ি, চালক ও অন্যান্য তথ্য", "fold": True}, field("driver_mobile", "চালকের মোবাইল", "tel"), field("notes", "মন্তব্য", "area")]}

def pages(path, q, n):
    trucks = [{"t": f"Bogura Ta {i:04}", "s": f"GE-{i:04}", "u": "/gate?id=%d" % i, "f": [{"l": "গ্রাহক", "v": who[i % 4], "p": "party"}, {"l": "অবস্থা", "v": "অপেক্ষায়", "p": "status", "badge": True, "tone": "warn"},
              {"l": "আনুমানিক বস্তা", "v": bn(120 + i * 7) + " বস্তা", "p": "quantity"}, {"l": "চালক", "v": "নমুনা চালক"}, {"l": "এসেছে", "v": "২০২৬-১২-২৫", "s": "৯:০৫ পূর্বাহ্ণ"}], "a": [{"l": "আলু জমা নিন", "u": "/inward", "i": "in", "main": True}, {"l": "ছাপান", "u": "/print"}]} for i in range(n + 3, 0, -1)]
    if path in ("/", "/dashboard"): return "এক নজরে", [
        {"k": "title", "x": "শুভ সকাল, নমুনা মালিক", "sub": "এখন হিমাগারের অবস্থা · CS-1 · নমুনা মৌসুম", "date": "২৫ ডিসেম্বর ২০২৬ (শুক্রবার)", "clock": True},
        {"k": "buttons", "items": [{"l": "কাজ শুরু করুন", "u": "/work", "main": True}, {"l": "প্রতিবেদন কেন্দ্র", "u": "/daily-report", "i": "chart"}]},
        {"k": "stats", "items": [{"l": "হিমাগারে মোট মজুত", "v": "১,২৩,৪৫৬", "unit": "বস্তা", "n": "ধারণক্ষমতা ২,০০,০০০ · সব মৌসুম", "ring": "৬২%"}, {"l": "অবশিষ্ট ধারণক্ষমতা", "v": "৭৬,৫৪৪", "unit": "বস্তা", "go": "মজুতের অবস্থান", "i": "layers", "u": "/storage"},
                                 {"l": "আজ আদায়", "v": "১,২৩,০০০ ৳", "i": "wallet", "go": "বিলের খাতা", "u": "/invoices"}, {"l": "বকেয়া", "v": "৪,৫৬,০০০ ৳", "i": "wallet", "tone": "warn", "go": "গ্রাহক", "u": "/customers"}]},
        {"k": "card", "title": "আপনার নজর প্রয়োজন", "badge": "৩", "blocks": [{"k": "list", "rows": [{"t": "গ্রাহকের মেয়াদ পেরোনো বকেয়া", "s": "পরিশোধের তারিখ পেরোনো বিল", "e": "৫০,০০০ ৳", "ic": "wallet", "u": "/customers", "tone": "bad"},
            {"t": "বিল যাচাই প্রয়োজন এমন এসআর", "s": "খসড়া ও বিল না হওয়া ভাড়া", "e": "১২", "ic": "list", "u": "/invoices", "tone": "warn"}, {"t": "জমার অপেক্ষায় ট্রাক", "e": bn(n + 3), "ic": "truck", "u": "/gate"}]}]},
        {"k": "card", "title": "আজ", "blocks": [{"k": "stats", "small": True, "items": [{"l": "আজ আলু জমা · বস্তা", "v": "১,২৫০", "i": "in"}, {"l": "আজ আলু খালাস · বস্তা", "v": "৪৮০", "i": "out"}]}]},
        {"k": "card", "title": "দ্রুত কাজ", "blocks": [{"k": "tiles", "items": [{"l": "নতুন গেট এন্ট্রি", "i": "gate", "u": "/gate#form-gate"}, {"l": "আলু জমা নিন", "i": "in", "u": "/inward"}, {"l": "নতুন গ্রাহক", "i": "people", "u": "/customers"}, {"l": "মিটার রিডিং লিখুন", "i": "bolt", "u": "/meter-readings"}]}]},
        {"k": "card", "title": "চেম্বার", "blocks": [{"k": "chambers", "items": [{"t": "চেম্বার ১", "p": 0.64, "v": "৬৪%", "s": "৩২,০০০ / ৫০,০০০ বস্তা", "temp": "৩.৬ °C", "wet": "৯০%"}, {"t": "চেম্বার ২", "p": 0.93, "v": "৯৩%", "s": "৪৬,৫০০ / ৫০,০০০ বস্তা", "temp": "৩.৪ °C", "wet": "৮৯%"}]}]}]
    if path == "/work": return "কাজ", [{"k": "title", "x": "কোন কাজটি করবেন?", "sub": "অপেক্ষার কাজ আগে গোনা আছে।"},
        {"k": "stats", "items": [{"l": "জমার অপেক্ষায় গাড়ি", "v": bn(n + 3), "n": "তালিকা খুলুন", "u": "/gate", "tone": "warn"}, {"l": "পকেট বরাদ্দের অপেক্ষায়", "v": "০", "n": "কিছু অপেক্ষায় নেই"}]},
        {"k": "card", "blocks": [{"k": "tabs", "items": [{"l": "আলু জমা", "c": "৩", "u": "/work", "on": True}, {"l": "আলু খালাস", "c": "৪", "u": "/work?focus=out"}, {"l": "বিল ও আদায়", "u": "/work?focus=bill"}, {"l": "বিদ্যুৎ", "u": "/work?focus=power"}]},
            {"k": "list", "rows": [{"t": "গেট এন্ট্রি করুন", "s": "আসা ট্রাকের তথ্য লিখুন।", "ic": "gate", "u": "/gate#form-gate"}, {"t": "আলু জমা নিন", "s": "স্লিপ স্ক্যান করে বস্তার সংখ্যা যাচাই করুন।", "ic": "in", "u": "/inward"}]}]}]
    if path == "/gate": return "গেট এন্ট্রি", [{"k": "title", "x": "গেট এন্ট্রি", "help": "আলু নামানোর আগে গাড়ির তথ্য লিখুন।"}, {"k": "opens", "items": [gate_form]}, {"k": "scan", "title": "গেট পাস / স্লিপ স্ক্যান করুন", "x": "গেট পাস স্ক্যান করলে ট্রাক বের হওয়া লেখা হবে।"},
        {"k": "card", "title": "ট্রাকের বর্তমান অবস্থা", "blocks": [{"k": "stats", "items": [{"l": "ভিতরে থাকা ট্রাক", "v": bn(n + 3)}, {"l": "আজ ঢুকেছে", "v": bn(n + 3)}]}, {"k": "tabs", "items": [{"l": "সব ট্রাক", "c": bn(n + 3), "u": "/gate", "on": True}, {"l": "অপেক্ষায়", "u": "/gate?yard=waiting"}]}, {"k": "list", "rows": trucks}]}]
    if path == "/customers": return "গ্রাহক", [{"k": "title", "x": "গ্রাহক", "help": "গ্রাহকের স্থায়ী হিসাব।"}, {"k": "card", "title": "রেকর্ড", "badge": "৬০", "blocks": [
        {"k": "filter", "to": "/customers", "fields": [field("filter", "খুঁজুন", ph="পুরো তালিকায় খুঁজুন"), field("status", "অবস্থা", "select", o=[["", "সব"], ["active", "সক্রিয়"]], v="")], "buttons": [{"l": "খুঁজুন", "main": True}]},
        {"k": "list", "rows": [{"t": f"{who[i % 4]} {bn(i)}", "u": "/customer?id=%d" % i, "f": [{"l": "হিসাব নম্বর", "v": f"DEMO-{i:03}", "p": "party"}, {"l": "মজুত", "v": bn(i * 13) + " বস্তা", "p": "quantity"}, {"l": "বকেয়া", "v": bn(i * 1500) + " ৳", "p": "amount"}, {"l": "মোবাইল", "v": "নমুনা"}]} for i in range(1, 61)]}, {"k": "pages", "x": "পাতা ১", "next": "/customers?page=2"}]}]
    if path == "/storage":
        kinds = ["empty", "partial", "full", "due", "booked", "reserved"]
        return "মজুতের অবস্থান", [{"k": "title", "x": "মজুতের অবস্থান", "sub": "পকেট চাপলে তার এসআর দেখাবে।"}, {"k": "tabs", "items": [{"l": "চেম্বার ১", "u": "/storage", "on": True}, {"l": "চেম্বার ২", "u": "/storage?chamber_id=2"}]},
            {"k": "legend", "items": [{"x": x, "c": c} for x, c in zip(["খালি", "আংশিক ভরা", "ভরা", "পাল্টানোর সময়", "বুকড", "সংরক্ষিত"], kinds)]}, {"k": "pockets", "items": [{"t": f"1-1-{i + 1}", "free": bn((i * 37) % 100), "n": bn(100 - (i * 37) % 100) + "/১০০", "state": kinds[i % 6], "id": str(i)} for i in range(48)]}]
    if path == "/daily-report": return "দৈনিক প্রতিবেদন", [{"k": "title", "x": "দৈনিক প্রতিবেদন"}, {"k": "card", "title": "শেষ দিনের মজুত", "blocks": [{"k": "grid", "heads": ["তারিখ", "মজুত বস্তা", "জমা"], "nums": [False, True, True], "rows": [{"c": [{"x": "২০২৬-১২-" + bn(f"{d:02}")}, {"x": bn(90000 + d * d * 40), "num": True}, {"x": bn(d * 11), "num": True}]} for d in range(1, 26)]}]},
        {"k": "note", "x": "এটি নমুনা প্রতিবেদন।", "tone": "warn"}, {"k": "facts", "items": [{"l": "মোট জমা", "v": "১,২৫০ বস্তা"}, {"l": "মোট খালাস", "v": "৪৮০ বস্তা"}]}]
    return shell_title(path), [{"k": "title", "x": shell_title(path)}, {"k": "empty", "x": "এখানে এখনও কিছু নেই।"}]

def shell_title(path): return next((i["title"] for g in shell["groups"] for i in g["items"] if i["path"] == path), "নমুনা পাতা")

class Site(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def count(self):
        global come
        n = int((time.time() - begun) / 40)
        if n != come:
            come = n
            log.write(f"{begun + n * 40:.2f} truck {n}\n")
        return n
    def answer(self, body, kind="text/html"):
        data = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", kind + "; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)
    def page(self, n, flash=()):
        u = urlsplit(self.path)
        title, blocks = pages(u.path, parse_qs(u.query), n)
        out = {"v": 2, "title": title, "path": "/dashboard" if u.path == "/" else self.path, "lang": "bn", "scope": "demo", "revision": f"r{n}", "unread": 120, "flash": list(flash), "blocks": blocks, "shellHash": "demo", "csrf": "x"}
        if self.headers.get("X-RBCS-Shell") != "demo": out["shell"] = shell
        self.answer(json.dumps(out), "application/json")
    def do_POST(self):
        n = self.count()
        sent = self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode("utf-8", "replace")
        log.write(f"{time.time():.2f} sent {self.path} {len(parse_qs(sent, keep_blank_values=True))} fields\n")
        self.page(n, [{"x": "গেট এন্ট্রি সংরক্ষণ হয়েছে।", "tone": "success"}])
    def do_GET(self):
        n = self.count()
        log.write(f"{time.time():.2f} asked {self.path.split('?')[0]}\n")
        if self.path.startswith("/live-status"): return self.answer(json.dumps({"scope": "demo", "revision": f"r{n}"}), "application/json")
        if self.path.startswith("/stock-flows/pocket"): return self.answer(json.dumps({"location": {"code": "1-1-1", "kind": "pocket", "capacity_sacks": 100, "stock_sacks": 60, "reserved_sacks": 0, "free_sacks": 40}, "lots": [{"lot_id": 1, "lot_number": "SR-DEMO-1", "customer": who[0], "sacks": 60, "rotation_due": True}]}), "application/json")
        if self.headers.get("X-RBCS-App"): return self.page(n)
        if self.path == "/gate":
            rows = "".join(f'<tr><td data-column="vehicle">Bogura Ta {i:04}<span class="cell-secondary">GE-{i:04}</span></td><td data-column="state">আলু নামানোর অপেক্ষায়<span class="cell-secondary">আলু জমা দিতে এসেছে</span></td>'
                           f'<td data-column="arrival">২০২৬-১২-২৫<span class="cell-secondary">৯:০৫ পূর্বাহ্ণ</span></td></tr>' for i in range(1, n + 4))
            return self.answer(f'<section class="panel gate-yard"><span class="yard-totals"><strong>{n + 3}</strong><strong>{n + 3}</strong><strong>0</strong></span></div>'
                    f'<a href="?yard=waiting"><strong>{n + 3}</strong></a><a href="?yard=working"><strong>0</strong></a><a href="?yard=ready"><strong>0</strong></a><tbody>{rows}</tbody></section>')
        self.answer('<strong class="dash-kpi-value">১,২৩,৪৫৬ <small>x</small></strong><span class="dash-today-icon is-in"></span><strong>১,২৫০</strong>'
                    '<span class="dash-today-icon is-out"></span><strong>৪৮০</strong>')

if __name__ == "__main__": ThreadingHTTPServer(("127.0.0.1", 8955), Site).serve_forever()
