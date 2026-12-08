#!/usr/bin/env bash
# H-FD-01 — isolated Singlepass compile-time bench (GitHub Actions runner only).
# Compiles each generated module with wasmer-compiler-singlepass 7.5.0 (VULN)
# and 7.6.0 (FIXED) and prints JSON lines with compile_ms.
# This isolates the compiler behaviour from the chain; the chain test is the
# deciding evidence, this is the control.
set -u
cd "$(dirname "$0")"
: > bench-results.jsonl

for ver in 75 76; do
  echo "=== wasmer-compiler-singlepass 7.$ver.0 ==="
  if [ "$ver" = "75" ]; then V="7.5.0"; else V="7.6.0"; fi
  (
    cd "bench/bench$ver"
    cargo run --release --quiet -- \
      ../modules/baseline.wasm ../modules/A-S.wasm ../modules/C-S.wasm ../modules/B-S.wasm \
      ../modules/A-M.wasm ../modules/C-M.wasm ../modules/B-M.wasm \
      ../modules/A-L.wasm ../modules/C-L.wasm ../modules/B-L.wasm \
      2>cargo-stderr.txt | tee "../bench-$V.jsonl"
  ) || { echo "BENCH $V FAILED (build or run error)"; tail -30 "bench/bench$ver/cargo-stderr.txt" 2>/dev/null; continue; }
  while IFS= read -r line; do
    echo "$line" | python3 -c "import json,sys; d=json.load(sys.stdin); d['wasmer']='7.$ver.0'; print(json.dumps(d))"
  done < "bench/bench-$V.jsonl" >> bench-results.jsonl
done

echo "=== SUMMARY ==="
cat bench-results.jsonl
