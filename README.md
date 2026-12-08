# H-FD-01 PoC — Wasmer Singlepass compile-time DoS via MsgStoreCode (GHSA-w8cf-q8hp-4933)

White-hat PoC, test chain ONLY. No mainnet, no live-chain contact, no funds,
no submission to any team. Single-node throwaway chain (`fetchd-poc-1`) plus an
isolated wasmer compile bench, both on the GitHub Actions runner.

## Question
Live fetchd `v0.15.2-rc0` bundles wasmvm `v3.0.10-rc.4` (private fork, tag
deleted) — its Wasmer version cannot be verified from public sources.
`code_upload_access` live = Everybody (verified by coordinator, ABCI query).
If the live binary's Singlepass is ≤7.5.0, a small crafted Wasm upload stalls
block production (Terra Classic precedent: ~8 uploads → one 616 s block;
dozens of copies → up to 37 min/block). If it is 7.6.0, uploads compile fast.

## Files
- `gen_wasm.py` — pure-Python generator + structural validator (no execution).
  10 modules in `modules/` (+ `manifest.json` with SHA-256):
  - `baseline.wasm` (107 B) — minimal valid contract, D=0/N=0.
  - Variants A (sequential empty blocks), B (nested blocks), C (blocks with
    inner const+drop), sizes S (D=256,N=256), M (D=1024,N=4096),
    L (D=2048,N=16384). A-M 15 KB, C-L 104 KB — "a few kilobytes" scale.
- `run_chain.sh` — pulls `fetchai/fetchd:v0.15.2-rc0-8c9efb4-musl` (the exact
  live binary), extracts `/usr/bin/fetchd`, inits a single-node chain
  (timeout_commit 500 ms, zero gas prices), stores baseline then triggers
  ascending, measuring broadcast wall time (CheckTx compile) + inclusion wall
  time (DeliverTx compile) + block-time gap. Stops at first stall (>60 s
  inclusion/gap, or broadcast/inclusion timeout 300 s).
- `run_bench.sh` + `bench/bench75|76/` — isolated control: compile every module
  with `wasmer-compiler-singlepass` 7.5.0 (vulnerable) vs 7.6.0 (fixed),
  reporting `compile_ms` per module.
- `.github/workflows/hfd01-poc.yml` — two parallel jobs (`wasmer-bench`,
  `chain-test`), `workflow_dispatch` with `max_size` input (S/M/L).

## Verdict rule
- Any trigger store with block-time gap or inclusion wall in MINUTES (or a
  300 s timeout / chain stall) → **CONFIRM** (Critical liveness).
- All trigger stores fast (<a few seconds, like baseline) AND bench shows
  7.5.0 slow / 7.6.0 fast → **GUGUR already_fixed**.
- Runner/infra failure, module rejected by validation, or bench+chain
  disagreeing without explanation → **[U]** with tried-solutions trail.

## Runs (max 3 per task budget)
| Run | Date (WIB) | Workflow run | Result |
|-----|-----------|--------------|--------|
| 1 | 8 Des 2026 ~20:29–20:38 | [48070670621](https://github.com/solpret/fetchd-hfd01-poc-2026-12-08/actions/runs/48070670621) | **[U] — setup gagal, 0 bukti.** chain-test GAGAL 2m16s exit 2: node tidak start (`invalid coin denomination: got afet, expected stake` — `bond_denom` genesis tidak diubah ke `afet`). wasmer-bench "sukses" 8m43s tapi 0 baris hasil (path modul `../modules/` salah dari `bench/bench75`, harus `../../modules/`; pipeline `| tee` menelan exit code cargo). Bukti: `runs/run1-2026-12-08/`. Perbaikan diusulkan di berkas vonis §4; run 2 menunggu keputusan koordinator. |
| 2 | 8 Des 2026 ~20:49–20:56 | [48074424307](https://github.com/solpret/fetchd-hfd01-poc-2026-12-08/actions/runs/48074424307) | **[U] — chain leg lengkap & cepat, bench leg gagal setup.** chain-test SUKSES 1m15s: 10/10 store INCLUDED, semua cepat (maks inclusion 4,81 dtk, maks gap 5,01 dtk — tanpa stall) pada biner live persis. wasmer-bench job "success" 6m38s tapi 0 baris hasil: E0277 (`Store::new(Singlepass)` ditolak rustc wasmer 7.5.0/7.6.0 — `From<Singlepass>` tidak ada untuk `Engine`); perbaikan run 2 (path + pipefail + unggah stderr) mengekspos bug ini — diagnosis run 1 tidak lengkap (E0277 tersembunyi di balik path salah). Label already_fixed TIDAK BOLEH diklaim tanpa kontrol bench. Bukti: `runs/run2-2026-12-08/`. Sisa budget 1 run (TERAKHIR); run 3 menunggu keputusan atas perbaikan API bench. |

## Notes / deviations from live
- Test chain `consensus_params.block.max_gas` is the CometBFT default (-1,
  unlimited); live fetchhub max_gas is 6,000,000. This only removes a gas cap
  that could mask the wall-time effect; the measured quantity is wall time,
  not gas. The Terra precedent filled a 100M gas limit, so the effect is not
  gas-dependent.
- Zero gas prices on the test chain only (no funds at risk, no real fees).
- The `wasmer-bench` job is a control, not the verdict: the chain test decides.
