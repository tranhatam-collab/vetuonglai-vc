#!/usr/bin/env bash
# LICH30 máy gates — repo structure + live probe (read-only). No deploy / no secrets.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LIVE_BASE="${LIVE_BASE:-https://vc.vetuonglai.com}"
PAGES_BASE="${PAGES_BASE:-https://vetuonglai-vc-7b7.pages.dev}"
REPO_FAIL=0
LIVE_FAIL=0
SCOPE=repo
pass(){ echo "PASS  $1"; }
fail(){
  echo "FAIL  $1"
  if [[ "$SCOPE" == "live" ]]; then LIVE_FAIL=1; else REPO_FAIL=1; fi
}
info(){ echo "INFO  $1"; }

echo "=== LICH30 máy · repo gates ==="
SCOPE=repo
# G1 verify API is JS Pages Function
if head -1 "$ROOT/functions/api/verify.js" | grep -q 'onRequestGet'; then pass "G1 verify API is onRequestGet JS"
else fail "G1 verify API missing/overwritten"; fi

# G2 issue + revoke APIs
for f in issue revoke; do
  if grep -q 'onRequestPost' "$ROOT/functions/api/$f.js"; then pass "G2 $f API onRequestPost"
  else fail "G2 $f API"; fi
done

# G3 share /v/:code
if grep -q 'onRequestGet' "$ROOT/functions/v/[code].js"; then pass "G3 share /v/:code function"
else fail "G3 share function"; fi

# G4 public paths
for p in verify/index.html issue/index.html index.html assets/styles.css; do
  if [[ -f "$ROOT/$p" ]]; then pass "G4 path $p"
  else fail "G4 missing $p"; fi
done

# G5 QR understands /v/
if grep -q 'parts\[0\].toLowerCase() === "v"' "$ROOT/verify/index.html"; then pass "G5 QR parses /v/ paths"
else fail "G5 QR /v/ parse"; fi

# G6 home links match public paths
if grep -q 'href="/verify/"' "$ROOT/index.html" && grep -q 'href="/issue/"' "$ROOT/index.html"; then
  pass "G6 home CTAs → /verify/ + /issue/"
else fail "G6 home CTA hrefs"; fi

# G7 no secrets committed
if git -C "$ROOT" grep -I -E 'ISSUE_SECRET\s*[:=]\s*["'\''][^"'\'']+["'\'']' -- . 2>/dev/null | grep -v 'env.ISSUE_SECRET' | grep -v 'REPLACE' | grep -q .; then
  fail "G7 possible secret literal in tree"
else pass "G7 no ISSUE_SECRET literals"; fi

# G8 overwrite lock present
if grep -q 'already_exists' "$ROOT/functions/api/issue.js"; then pass "G8 issue overwrite lock"
else fail "G8 overwrite lock"; fi

echo
echo "=== LICH30 máy · live gates (read-only) ==="
SCOPE=live
probe(){
  local base="$1" path="$2" want_ctype="$3" label="$4"
  local needle="${5:-}"
  local out code ctype body
  out=$(curl -sS -o /tmp/lich30_body -w "%{http_code}|%{content_type}" --max-time 20 "${base}${path}" || echo "000|")
  code="${out%%|*}"; ctype="${out#*|}"
  body=$(head -c 160 /tmp/lich30_body 2>/dev/null | tr '\n' ' ')
  if [[ "$code" != "200" || "$ctype" != *"$want_ctype"* ]]; then
    fail "$label → $code $ctype | $body"; return
  fi
  if grep -q 'assets_binding_missing' /tmp/lich30_body 2>/dev/null; then
    fail "$label → assets_binding_missing"; return
  fi
  if [[ "$want_ctype" == "json" ]] && ! grep -q '"ok"' /tmp/lich30_body 2>/dev/null; then
    fail "$label → 200 but not verify JSON ($body)"; return
  fi
  # Reject marketing SPA shell mistakenly served as app routes
  if grep -q 'data-domain="vc"' /tmp/lich30_body 2>/dev/null && [[ -n "$needle" ]]; then
    fail "$label → marketing SPA shell (not VC app)"; return
  fi
  if [[ -n "$needle" ]] && ! grep -q "$needle" /tmp/lich30_body 2>/dev/null; then
    fail "$label → missing marker '$needle' ($body)"; return
  fi
  pass "$label → $code $ctype"
}

info "custom domain $LIVE_BASE"
probe "$LIVE_BASE" "/api/verify?code=VC-2026-0001" "json" "L1 live API verify"
probe "$LIVE_BASE" "/verify/" "text/html" "L2 live /verify/" "Xác Minh Chứng Chỉ"
probe "$LIVE_BASE" "/issue/" "text/html" "L3 live /issue/" "Cấp Chứng Chỉ"
probe "$LIVE_BASE" "/v/VC-2026-0001" "text/html" "L4 live /v/:code" "Vetuonglai VC"

info "pages.dev $PAGES_BASE"
probe "$PAGES_BASE" "/api/verify?code=VC-2026-0001" "json" "P1 pages API verify"
probe "$PAGES_BASE" "/verify/" "text/html" "P2 pages /verify/" "Xác Minh Chứng Chỉ"

echo
REPO_STATUS=$([[ "$REPO_FAIL" -eq 0 ]] && echo GO || echo NO-GO)
LIVE_STATUS=$([[ "$LIVE_FAIL" -eq 0 ]] && echo GO || echo NO-GO)
if [[ "$REPO_FAIL" -eq 0 && "$LIVE_FAIL" -eq 0 ]]; then
  echo "STATUS: GO · repo=$REPO_STATUS · live=$LIVE_STATUS"
  exit 0
fi
echo "STATUS: NO-GO · repo=$REPO_STATUS · live=$LIVE_STATUS"
exit 1
