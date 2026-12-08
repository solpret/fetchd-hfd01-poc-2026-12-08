#!/usr/bin/env bash
# H-FD-01 PoC — single-node fetchd test chain (GitHub Actions runner only).
# NO mainnet, NO live chain contact. Local throwaway chain, chain-id fetchd-poc-1.
# Measures MsgStoreCode wall time (CheckTx broadcast + block inclusion) for a
# baseline module and crafted trigger modules, ascending size. Stops at the
# first store that stalls (broadcast or inclusion > 180 s) — that IS the signal.
set -u
cd "$(dirname "$0")"

IMAGE="fetchai/fetchd:v0.15.2-rc0-8c9efb4-musl"
CHAIN_ID="fetchd-poc-1"
HOME_DIR="$PWD/chain-home"
FETCHD="$PWD/fetchd"
RESULTS="$PWD/results.jsonl"
NODE_LOG="$PWD/node.log"
: > "$RESULTS"

log() { echo "[$(date -u +%H:%M:%S)] $*"; }

# ---------- 1. get the exact live binary ----------
log "pulling $IMAGE"
docker pull "$IMAGE" 2>&1 | tail -3
CID=$(docker create "$IMAGE" 2>/dev/null)
if [ -z "$CID" ]; then log "FATAL: docker create failed"; exit 2; fi
docker cp "$CID:/usr/bin/fetchd" "$FETCHD" || { log "FATAL: docker cp /usr/bin/fetchd failed"; docker inspect "$IMAGE" | head -40; exit 2; }
docker rm "$CID" >/dev/null
chmod +x "$FETCHD"
log "binary: $(file "$FETCHD" | cut -c1-160)"
"$FETCHD" version --long 2>&1 | head -30 | tee version-long.txt

# ---------- 2. init single-node chain ----------
export HOME="$PWD"
rm -rf "$HOME_DIR"
"$FETCHD" init testnode --chain-id "$CHAIN_ID" --home "$HOME_DIR" >/dev/null 2>&1
# run-1 fix: bond_denom default genesis is "stake" but all funds/gentx are in
# afet — InitGenesis failed "got afet, expected stake". Set every denom to
# afet BEFORE collect-gentxs (run 1 root cause, see runs/run1-2026-12-08/RUN1.md).
python3 - "$HOME_DIR/config/genesis.json" <<'EOF'
import json, sys
p = sys.argv[1]
g = json.load(open(p))
try:
    g["app_state"]["staking"]["params"]["bond_denom"] = "afet"
except KeyError:
    print("FATAL: staking.params.bond_denom not found in genesis", file=sys.stderr); sys.exit(1)
try:
    g["app_state"]["mint"]["params"]["mint_denom"] = "afet"
except KeyError:
    print("WARN: mint.params.mint_denom not found, skipping")
try:
    for c in g["app_state"]["gov"]["params"].get("min_deposit", []):
        c["denom"] = "afet"
    for c in g["app_state"]["gov"]["params"].get("expedited_min_deposit", []):
        c["denom"] = "afet"
except KeyError:
    print("WARN: gov.params deposits not found, skipping")
try:
    g["app_state"]["crisis"]["constant_fee"]["denom"] = "afet"
except KeyError:
    print("WARN: crisis.constant_fee.denom not found, skipping")
json.dump(g, open(p, "w"), indent=2)
print("genesis denoms -> afet (staking/mint/gov/crisis)")
EOF
grep -q '"bond_denom": "afet"' "$HOME_DIR/config/genesis.json" && log "bond_denom=afet OK" || { log "FATAL: bond_denom edit failed"; exit 2; }
"$FETCHD" keys add tester --keyring-backend test --home "$HOME_DIR" >/dev/null 2>&1
TESTER=$("$FETCHD" keys show tester -a --keyring-backend test --home "$HOME_DIR")
log "tester: $TESTER"
"$FETCHD" genesis add-genesis-account "$TESTER" 1000000000000000000000000afet --home "$HOME_DIR" >/dev/null 2>&1
"$FETCHD" genesis gentx tester 1000000000000000000000afet --chain-id "$CHAIN_ID" \
  --keyring-backend test --home "$HOME_DIR" >/dev/null 2>&1
"$FETCHD" genesis collect-gentxs --home "$HOME_DIR" >/dev/null 2>&1
"$FETCHD" genesis validate-genesis --home "$HOME_DIR" 2>&1 | tail -2
# fast blocks; zero fees (test chain only)
sed -i 's/timeout_commit = "1s"/timeout_commit = "500ms"/' "$HOME_DIR/config/config.toml"
grep -q 'timeout_commit = "500ms"' "$HOME_DIR/config/config.toml" && log "timeout_commit=500ms OK"

# ---------- 3. start node ----------
log "starting node"
nohup "$FETCHD" start --home "$HOME_DIR" --minimum-gas-prices 0afet \
  --rpc.laddr tcp://127.0.0.1:26657 --api.enable --api.address tcp://127.0.0.1:1317 \
  > "$NODE_LOG" 2>&1 &
NODE_PID=$!
trap 'kill $NODE_PID 2>/dev/null; true' EXIT
for i in $(seq 1 60); do
  H=$(curl -s --max-time 3 http://127.0.0.1:26657/status 2>/dev/null | python3 -c "import json,sys; print(json.load(sys.stdin)['result']['sync_info']['latest_block_height'])" 2>/dev/null || echo 0)
  if [ "${H:-0}" -ge 2 ] 2>/dev/null; then log "chain up at height $H"; break; fi
  sleep 2
done
if [ "${H:-0}" -lt 2 ] 2>/dev/null; then log "FATAL: chain did not start"; tail -60 "$NODE_LOG"; exit 2; fi
"$FETCHD" query wasm params --node tcp://127.0.0.1:26657 --output json 2>&1 | tee wasm-params.json | head -20

block_time() { # height -> ISO time
  curl -s --max-time 5 "http://127.0.0.1:26657/block?height=$1" | python3 -c "import json,sys; print(json.load(sys.stdin)['result']['block']['header']['time'])" 2>/dev/null
}
height_now() {
  curl -s --max-time 3 http://127.0.0.1:26657/status | python3 -c "import json,sys; print(json.load(sys.stdin)['result']['sync_info']['latest_block_height'])" 2>/dev/null || echo 0
}

# ---------- 4. store one module, measure ----------
# $1 = name, $2 = file. Writes one JSON line to results.jsonl.
store_and_measure() {
  local name="$1" file="$2"
  local sha size t0 t1 rc txhash h0 h1 bt0 bt1 gap incl
  sha=$(sha256sum "$file" | cut -d' ' -f1)
  size=$(stat -c%s "$file")
  log "=== STORE $name ($file, ${size}B, sha256 ${sha:0:16}...) ==="
  h0=$(height_now)
  t0=$(date +%s.%N)
  set +e
  OUT=$(timeout 300 "$FETCHD" tx wasm store "$file" --from tester --chain-id "$CHAIN_ID" \
    --keyring-backend test --home "$HOME_DIR" --node tcp://127.0.0.1:26657 \
    --gas 200000000 --gas-prices 0afet --broadcast-mode sync -y --output json 2>&1)
  rc=$?
  set -e
  t1=$(date +%s.%N)
  local bc_wall
  bc_wall=$(python3 -c "print(f'{$t1-$t0:.3f}')")
  txhash=$(echo "$OUT" | python3 -c "import json,sys; print(json.load(sys.stdin).get('txhash',''))" 2>/dev/null || echo "")
  log "broadcast rc=$rc wall=${bc_wall}s txhash=${txhash:-none}"
  echo "$OUT" | head -5
  if [ -z "$txhash" ]; then
    python3 - "$name" "$file" "$sha" "$size" "$bc_wall" "$rc" <<'EOF' >> "$RESULTS"
import json,sys
print(json.dumps({"name":sys.argv[1],"file":sys.argv[2],"sha256":sys.argv[3],
 "bytes":int(sys.argv[4]),"broadcast_wall_s":float(sys.argv[5]),
 "broadcast_rc":int(sys.argv[6]),"txhash":"","status":"BROADCAST_FAILED_OR_TIMEOUT"}))
EOF
    log "STALL-SIGNAL: broadcast failed/timed out for $name"
    return 1
  fi
  # poll inclusion (DeliverTx compiles again) up to 300 s
  local waited=0
  h1=""
  while [ "$waited" -lt 300 ]; do
    h1=$("$FETCHD" query tx "$txhash" --node tcp://127.0.0.1:26657 --output json 2>/dev/null | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('height',''))" 2>/dev/null || echo "")
    if [ -n "$h1" ]; then break; fi
    sleep 2; waited=$((waited+2))
  done
  local t2 incl_wall
  t2=$(date +%s.%N)
  incl_wall=$(python3 -c "print(f'{$t2-$t0:.3f}')")
  if [ -z "$h1" ]; then
    log "STALL-SIGNAL: tx $txhash not included after 300s (height now $(height_now))"
    python3 - "$name" "$file" "$sha" "$size" "$bc_wall" "$txhash" "$incl_wall" <<'EOF' >> "$RESULTS"
import json,sys
print(json.dumps({"name":sys.argv[1],"file":sys.argv[2],"sha256":sys.argv[3],
 "bytes":int(sys.argv[4]),"broadcast_wall_s":float(sys.argv[5]),"txhash":sys.argv[6],
 "inclusion_wall_s":float(sys.argv[7]),"included_height":None,"status":"NOT_INCLUDED_300S_STALL"}))
EOF
    return 1
  fi
  bt0=$(block_time "$h0"); bt1=$(block_time "$h1")
  gap=$(python3 - "$bt0" "$bt1" <<'EOF'
import sys, datetime
def p(s):
    return datetime.datetime.fromisoformat(s.replace("Z","+00:00"))
print(f"{(p(sys.argv[2])-p(sys.argv[1])).total_seconds():.3f}")
EOF
)
  log "included height=$h1 inclusion_wall=${incl_wall}s block_time_gap=${gap}s (h0=$h0 $bt0 -> h1 $bt1)"
  python3 - "$name" "$file" "$sha" "$size" "$bc_wall" "$txhash" "$incl_wall" "$h1" "$gap" <<'EOF' >> "$RESULTS"
import json,sys
print(json.dumps({"name":sys.argv[1],"file":sys.argv[2],"sha256":sys.argv[3],
 "bytes":int(sys.argv[4]),"broadcast_wall_s":float(sys.argv[5]),"txhash":sys.argv[6],
 "inclusion_wall_s":float(sys.argv[7]),"included_height":int(sys.argv[8]),
 "block_time_gap_s":float(sys.argv[9]),"status":"INCLUDED"}))
EOF
  # stall verdict: inclusion wall or block gap in minutes
  python3 -c "import sys; sys.exit(0 if float('$incl_wall') > 60 or float('$gap') > 60 else 1)" && return 1
  return 0
}

# ---------- 5. sequence: baseline first, then ascending triggers ----------
# Stop (rc=1 from store_and_measure) at first stall / failure.
store_and_measure baseline modules/baseline.wasm || { log "baseline store rc=$? (0=fast, 1=stall/fail)"; }
# S sanity (expect fast), then M, then L; variants A, C, B per size.
for spec in A-S C-S B-S A-M C-M B-M A-L C-L B-L; do
  if [ "${MAX_SIZE:-L}" = "S" ] && [[ "$spec" == *-M || "$spec" == *-L ]]; then continue; fi
  if [ "${MAX_SIZE:-L}" = "M" ] && [[ "$spec" == *-L ]]; then continue; fi
  if ! store_and_measure "$spec" "modules/$spec.wasm"; then
    log "STOPPING sequence after $spec (stall/failure signal)"
    break
  fi
done

log "=== RESULTS ==="
cat "$RESULTS"
log "final height: $(height_now)"
log "node log tail:"
tail -30 "$NODE_LOG"
kill $NODE_PID 2>/dev/null; true
