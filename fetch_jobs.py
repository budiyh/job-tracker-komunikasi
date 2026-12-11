import csv
import os
import re
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET

CSV_PATH = "targets.csv"
KEYWORDS = (
    "corporate communication",
    "corporate communications",
    "public relations",
    "media relations",
    "internal communication",
    "komunikasi korporat",
    "humas",
    "editorial",
    "content strategist",
    "brand communication",
    "external relations",
)

FEEDS = [
    ("WeWorkRemotely_Marketing", "https://weworkremotely.com/categories/remote-marketing-jobs.rss"),
    ("Himalayas_Jobs", "https://himalayas.app/jobs/rss"),
]

EMAIL_RE = re.compile(r"[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}")

def load_existing_keys(path):
    keys = set()
    if not os.path.exists(path):
        return keys
    with open(path, mode="r", encoding="utf-8-sig", newline="") as f:
        reader = csv.DictReader(f)
        for row in reader:
            comp = (row.get("Company") or row.get("company") or "").strip().lower()
            role = (row.get("Role") or row.get("role") or "").strip().lower()
            if comp or role:
                keys.add((comp, role))
    return keys

def ensure_csv_header(path):
    if os.path.exists(path) and os.path.getsize(path) > 0:
        with open(path, mode="r", encoding="utf-8-sig", newline="") as f:
            reader = csv.reader(f)
            header = next(reader, None)
            if header:
                return header
    header = ["Company", "Role", "Location", "Platform", "Email", "Notes"]
    with open(path, mode="w", encoding="utf-8", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(header)
    return header

def split_company_role(title):
    if ":" in title:
        left, right = [part.strip() for part in title.split(":", 1)]
        return left, right
    if " at " in title:
        left, right = [part.strip() for part in title.rsplit(" at ", 1)]
        return right, left
    if " - " in title:
        left, right = [part.strip() for part in title.split(" - ", 1)]
        return left, right
    return "Perusahaan Target (RSS)", title

def fetch_url_with_redirects(url, timeout=10, max_redirects=5):
    opener = urllib.request.build_opener(urllib.request.HTTPRedirectHandler())
    current_url = url
    for _ in range(max_redirects + 1):
        req = urllib.request.Request(
            current_url,
            headers={
                "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36",
                "Accept": "application/rss+xml, application/xml, text/xml, */*",
            },
        )
        try:
            with opener.open(req, timeout=timeout) as resp:
                return resp.read()
        except urllib.error.HTTPError as err:
            if err.code in (301, 302, 307, 308):
                loc = err.headers.get("Location")
                if loc:
                    current_url = urllib.request.urljoin(current_url, loc)
                    continue
            raise
    raise urllib.error.URLError("Terlalu banyak redirect")

def fetch_rss_items(platform, url):
    xml_data = fetch_url_with_redirects(url, timeout=10)
    root = ET.fromstring(xml_data)
    items = []
    for item in root.findall(".//item"):
        title = (item.findtext("title") or "").strip()
        desc = (item.findtext("description") or "").strip()
        link = (item.findtext("link") or "").strip()
        combined = f"{title} {desc}".lower()
        if not any(kw in combined for kw in KEYWORDS):
            continue
        company, role = split_company_role(title)
        emails = [e for e in EMAIL_RE.findall(desc) if not e.lower().endswith((".png", ".jpg", ".gif"))]
        email = emails[0] if emails else ""
        items.append({
            "Company": company,
            "Role": role,
            "Location": "Jakarta / Remote",
            "Platform": platform,
            "Email": email,
            "Notes": f"Auto-fetch: {link}" if link else "Auto-fetch RSS",
        })
    return items

def main():
    header = ensure_csv_header(CSV_PATH)
    existing = load_existing_keys(CSV_PATH)
    added = 0
    with open(CSV_PATH, mode="a", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=header, extrasaction="ignore")
        for platform, url in FEEDS:
            try:
                for entry in fetch_rss_items(platform, url):
                    key = (entry["Company"].lower(), entry["Role"].lower())
                    if key in existing:
                        continue
                    writer.writerow(entry)
                    existing.add(key)
                    added += 1
                    print(f"[NEW] {entry['Company']} - {entry['Role']} ({entry['Email'] or 'Tanpa email'})")
            except Exception as exc:
                print(f"[WARN] Gagal mengambil feed {platform}: {exc}")
    print(f"Total lowongan baru ditambahkan ke {CSV_PATH}: {added}")

if __name__ == "__main__":
    main()
