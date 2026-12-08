#!/usr/bin/env bash
# H-FD-01 — isolated Singlepass compile-time bench (GitHub Actions runner only).
# Compiles each generated module with wasmer-compiler-singlepass 7.5.0 (VULN)
# and 7.6.0 (FIXED) and prints JSON lines with compile_ms.
# This isolates the compiler behaviour from the chain; the chain test is the
# deciding evidence, this is the control.
set -u
set -o pipefail
cd "$(dirname "$0")"
: > bench-results.jsonl

for ver in 75 76; do
  if [ "$ver" = "75" ]; then V="7.5.0"; else V="7.6.0"; fi
  echo "=== wasmer-compiler-singlepass $V ==="
  (
    cd "bench/bench$ver"
    cargo run --release --quiet -- \
      ../../modules/baseline.wasm ../../modules/A-S.wasm ../../modules/C-S.wasm ../../modules/B-S.wasm \
      ../../modules/A-M.wasm ../../modules/C-M.wasm ../../modules/B-M.wasm \
      ../../modules/A-L.wasm ../../modules/C-L.wasm ../../modules/B-L.wasm \
      2>cargo-stderr.txt | tee "../bench-$V.jsonl"
  ) || { echo "BENCH $V FAILED (build or run error)"; tail -30 "bench/bench$ver/cargo-stderr.txt" 2>/dev/null; continue; }
  # run-1 fix: cargo panic used to be swallowed by `tee` (exit 0) and the job
  # "succeeded" with 0 bytes. pipefail above makes the failure propagate;
  # this guard also fails closed on empty output.
  if [ ! -s "bench/bench-$V.jsonl" ]; then
    echo "BENCH $V FAILED (empty output, 0 lines)"; tail -30 "bench/bench$ver/cargo-stderr.txt" 2>/dev/null; continue
  fi
  while IFS= read -r line; do
    echo "$line" | python3 -c "import json,sys; d=json.load(sys.stdin); d['wasmer']='7.$ver.0'; print(json.dumps(d))"
  done < "bench/bench-$V.jsonl" >> bench-results.jsonl
done

echo "=== SUMMARY ==="
cat bench-results.jsonl
