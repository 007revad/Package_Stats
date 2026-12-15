#!/usr/bin/env bash
# Builds data/cloudflare.txt from the Cloudflare Analytics Engine (last 7 days).
# Same queries and report layout as log_spk_cloudflare.sh, so cloudflare.html reads it unchanged.
# Needs CF_ACCOUNT_ID and CF_API_TOKEN in the environment (GitHub Actions secrets).
# Usage: bash scripts/cloudflare_stats.sh [output-file]
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

: "${CF_ACCOUNT_ID:?CF_ACCOUNT_ID is not set. Add it as a repository secret.}"
: "${CF_API_TOKEN:?CF_API_TOKEN is not set. Add it as a repository secret.}"

out="${1:-data/cloudflare.txt}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

query_ae() {   # query_ae <name> <sql>  -> $tmp/<name>.json
    curl -sS --fail-with-body --max-time 60 \
        "https://api.cloudflare.com/client/v4/accounts/${CF_ACCOUNT_ID}/analytics_engine/sql" \
        -H "Authorization: Bearer ${CF_API_TOKEN}" \
        -H "Content-Type: text/plain" \
        --data-raw "$2" -o "$tmp/$1.json" || {
            echo "::error::Cloudflare query '$1' failed: $(head -c 300 "$tmp/$1.json" 2>/dev/null)"
            exit 1
        }
}

query_ae countries "SELECT blob1 AS country, count() AS requests FROM spkrepo_requests WHERE timestamp > now() - INTERVAL '7' DAY GROUP BY country ORDER BY requests DESC"
query_ae models    "SELECT blob2 AS model, count() AS requests FROM spkrepo_requests WHERE timestamp > now() - INTERVAL '7' DAY GROUP BY model ORDER BY requests DESC"
query_ae platforms "SELECT blob4 AS platform, count() AS requests FROM spkrepo_requests WHERE timestamp > now() - INTERVAL '7' DAY GROUP BY platform ORDER BY requests DESC"
query_ae unique    "SELECT COUNT(DISTINCT blob5) AS unique_ips FROM spkrepo_requests WHERE timestamp > now() - INTERVAL '7' DAY"
query_ae dsm       "SELECT blob6 AS dsm_version, count() AS requests FROM spkrepo_requests WHERE timestamp > now() - INTERVAL '7' DAY AND blob6 != '' GROUP BY dsm_version ORDER BY requests DESC"
query_ae topips    "SELECT blob5 AS ip, count() AS requests FROM spkrepo_requests WHERE timestamp > now() - INTERVAL '7' DAY GROUP BY ip ORDER BY requests DESC LIMIT 5"

# The report is built in a temp file and only moved into place when complete,
# so a failed run never overwrites last week's report.
python3 -I - "$tmp" "$tmp/report.txt" <<'PY'
import json, sys

tmp, outpath = sys.argv[1], sys.argv[2]

def rows(name):
    with open(f"{tmp}/{name}.json", encoding="utf-8") as f:
        try:
            obj = json.load(f)
        except ValueError:
            sys.exit(f"::error::Cloudflare query '{name}' did not return JSON")
    if not isinstance(obj, dict) or not isinstance(obj.get("data"), list):
        sys.exit(f"::error::Cloudflare query '{name}' returned no data: {str(obj)[:300]}")
    return obj["data"]

def mask(ip):
    # The repo is public, so only the first part of each address is published.
    if ":" in ip:
        return ip.split(":")[0] + ":xxxx:xxxx"
    p = ip.split(".")
    return p[0] + ".xxx.xxx.xxx" if len(p) == 4 else "xxx"

prefix = "synology_"
countries = [(r["country"], int(r["requests"])) for r in rows("countries")]
models = [(r["model"][len(prefix):] if r["model"].startswith(prefix) else r["model"], int(r["requests"])) for r in rows("models")]
platforms = [(r["platform"], int(r["requests"])) for r in rows("platforms")]
u = rows("unique")
unique_ips = int(u[0]["unique_ips"]) if u else 0
dsm = [(r["dsm_version"], int(r["requests"])) for r in rows("dsm")]
top_ips = [(mask(r["ip"]), int(r["requests"])) for r in rows("topips")]

total = sum(c for _, c in models)
if total == 0:
    sys.exit("::error::Cloudflare returned 0 requests; keeping the existing report")

with open(outpath, "w", encoding="utf-8") as f:
    def p(s=""):
        print(s, file=f)
    p("-------- Cloudflare Worker Stats --------")
    p("  {:<6} {}".format(total, "Total Requests"))
    p("  {:<6} {}".format(unique_ips, "Unique IPs"))
    p(" \n-------- Top 5 IPs (last 7 days) --------")
    for ip, c in top_ips:
        p("  {:<6} {}".format(c, ip))
    p("--------------------------------------")
    p(" \n-------- DSM Versions (last 7 days) --------")
    for v, c in dsm:
        p("  {:<6} {}".format(c, v))
    p("--------------------------------------")
    p("  {:<6} {}".format(len(dsm), "Different DSM Versions"))
    p(" \n-------- CPU Platforms (last 7 days) --------")
    for v, c in platforms:
        p("  {:<6} {}".format(c, v))
    p("--------------------------------------")
    p("  {:<6} {}".format(len(platforms), "Different Platforms"))
    p(" \n-------- Models (last 7 days) --------")
    for v, c in models:
        p("  {:<6} {}".format(c, v))
    p("--------------------------------------")
    p("  {:<6} {}".format(len(models), "Different Models"))
    p(" \n-------- Countries (last 7 days) --------")
    for v, c in countries:
        p("  {:<6} {}".format(v, c))
    p("--------------------------------------")
    p("  {:<6} {}".format(len(countries), "Different Countries"))
PY

mkdir -p "$(dirname "$out")"
mv "$tmp/report.txt" "$out"
echo "Saved $out ($(wc -l < "$out") lines)"
