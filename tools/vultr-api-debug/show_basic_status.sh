#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "用法: $0 <VULTR_API_TOKEN> <INSTANCE_ID>"
  echo "示例: $0 'your_token_here' 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx'"
  echo ""
  echo "也支持环境变量:"
  echo "  VULTR_API_TOKEN=... VULTR_INSTANCE_ID=... $0"
fi

TOKEN="${1:-${VULTR_API_TOKEN:-}}"
INSTANCE_ID="${2:-${VULTR_INSTANCE_ID:-}}"

if [[ -z "${TOKEN}" || -z "${INSTANCE_ID}" ]]; then
  echo "错误: 缺少 token 或 instance id"
  exit 1
fi

ACCOUNT_BW_URL="https://api.vultr.com/v2/account/bandwidth"
INSTANCE_URL="https://api.vultr.com/v2/instances/${INSTANCE_ID}"
INSTANCE_BW_URL="https://api.vultr.com/v2/instances/${INSTANCE_ID}/bandwidth"

fetch_json_or_fail() {
  local url="$1"
  local name="$2"
  local body_file
  body_file="$(mktemp)"

  local status
  status="$(curl -sS -o "${body_file}" -w "%{http_code}" "${url}" \
    -H "Authorization: Bearer ${TOKEN}" \
    -H "Accept: application/json")"

  local body
  body="$(python3 - <<'PY' "${body_file}"
import sys
from pathlib import Path
print(Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace"))
PY
)"
  rm -f "${body_file}"

  if [[ "${status}" -lt 200 || "${status}" -ge 300 ]]; then
    echo "请求失败: ${name} (HTTP ${status})"
    echo "URL: ${url}"
    echo "响应体: ${body}"
    exit 2
  fi

  if [[ -z "${body}" ]]; then
    echo "请求失败: ${name} 返回空响应"
    echo "URL: ${url}"
    exit 3
  fi

  python3 - <<'PY' "${body}" "${name}" >/dev/null
import json
import sys
body = sys.argv[1]
name = sys.argv[2]
try:
    json.loads(body)
except Exception as e:
    print(f"请求失败: {name} 返回非 JSON 内容: {e}")
    print(body)
    raise SystemExit(4)
PY

  printf "%s" "${body}"
}

ACCOUNT_BW_JSON="$(fetch_json_or_fail "${ACCOUNT_BW_URL}" "account/bandwidth")"
INSTANCE_JSON="$(fetch_json_or_fail "${INSTANCE_URL}" "instance")"
INSTANCE_BW_JSON="$(fetch_json_or_fail "${INSTANCE_BW_URL}" "instance/bandwidth")"

python3 - <<'PY' "$INSTANCE_ID" "$ACCOUNT_BW_JSON" "$INSTANCE_JSON" "$INSTANCE_BW_JSON"
import json
import sys
from datetime import datetime, timezone
import calendar

instance_id = sys.argv[1]
account_bw = json.loads(sys.argv[2])
instance = json.loads(sys.argv[3])
instance_bw = json.loads(sys.argv[4])

def as_float(v, default=0.0):
    try:
        return float(v)
    except Exception:
        return default

def parse_unix(v):
    if v is None:
        return None
    val = as_float(v, None)
    if val is None:
        return None
    if val > 9_999_999_999:
        val /= 1000.0
    return datetime.fromtimestamp(val, tz=timezone.utc)

def parse_iso(v):
    if not v:
        return None
    s = str(v).replace("Z", "+00:00")
    try:
        return datetime.fromisoformat(s)
    except Exception:
        return None

def next_month_same_day(dt):
    y, m, d = dt.year, dt.month, dt.day
    if m == 12:
        y2, m2 = y + 1, 1
    else:
        y2, m2 = y, m + 1
    last_day = calendar.monthrange(y2, m2)[1]
    d2 = min(d, last_day)
    return dt.replace(year=y2, month=m2, day=d2)

def derive_subscription_cycle_end(created_at, now):
    if created_at is None:
        return None
    end = created_at
    guard = 0
    while end <= now and guard < 300:
        end = next_month_same_day(end)
        guard += 1
    return end

def sum_bandwidth_bytes(root):
    if not isinstance(root, dict):
        return 0.0
    if "bandwidth" in root and isinstance(root["bandwidth"], dict):
        rows = root["bandwidth"].values()
    elif "bandwidth_history" in root and isinstance(root["bandwidth_history"], list):
        rows = root["bandwidth_history"]
    else:
        rows = []
    total = 0.0
    for r in rows:
        if not isinstance(r, dict):
            continue
        total += as_float(r.get("incoming_bytes", r.get("incoming", 0)))
        total += as_float(r.get("outgoing_bytes", r.get("outgoing", 0)))
    return total

now = datetime.now(timezone.utc)

inst = instance.get("instance", instance if isinstance(instance, dict) else {})
allowed_gb = as_float(inst.get("allowed_bandwidth", 0))
created_at = parse_iso(inst.get("date_created"))

proj_end = parse_unix(
    account_bw.get("bandwidth", {})
    .get("current_month_projected", {})
    .get("timestamp_end")
)

sub_end = derive_subscription_cycle_end(created_at, now)
cycle_end = sub_end or proj_end

used_gb = sum_bandwidth_bytes(instance_bw) / 1_073_741_824
remain_gb = max(0.0, allowed_gb - used_gb)
usage_percent = (used_gb / allowed_gb * 100.0) if allowed_gb > 0 else 0.0

if cycle_end:
    seconds_left = (cycle_end - now).total_seconds()
    days_left = max(0, int((seconds_left + 86399) // 86400))
else:
    days_left = 0

def fmt_dt(dt):
    if not dt:
        return "--"
    return f"{dt.isoformat()} (UTC) / {dt.astimezone().isoformat()} (Local)"

print("=== VPS 基本状态 ===")
print(f"Instance ID          : {instance_id}")
print(f"订阅周期结束(推导)     : {fmt_dt(sub_end)}")
print(f"流量周期结束(projected): {fmt_dt(proj_end)}")
print(f"当前用于显示的周期结束  : {fmt_dt(cycle_end)}")
print(f"剩余天数              : {days_left}")
print(f"总流量(GB)            : {allowed_gb:.2f}")
print(f"已用流量(GB)          : {used_gb:.2f}")
print(f"剩余流量(GB)          : {remain_gb:.2f}")
print(f"使用率(%)             : {usage_percent:.1f}")
PY
