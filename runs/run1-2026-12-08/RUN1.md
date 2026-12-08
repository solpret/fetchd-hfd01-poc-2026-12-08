# Run 1 — H-FD-01 PoC — 8 Des 2026 ~20:29–20:38 WIB — [U]

**Run:** https://github.com/solpret/fetchd-hfd01-poc-2026-12-08/actions/runs/48070670621
(ID 48070670621, `workflow_dispatch`, max_size=L, commit `1e3d557`, durasi total ~9 mnt, status akhir **failure**.)

## Hasil

| Job | Durasi | Hasil |
|-----|--------|-------|
| chain-test (ID 147492413048) | 2m16s | **GAGAL, exit code 2** — node tidak pernah start, 0 store diuji |
| wasmer-bench (ID 147492413663) | 8m43s | **"sukses" tapi 0 baris hasil** — semua 3 berkas jsonl 0 byte |

## Bukti (TERVERIFIKASI dari log + artefak run)

**Chain-test — bug denom genesis (setup skrip, bukan infra runner, bukan hipotesis):**
- Docker pull + ekstrak biner BERHASIL (`fetchai/fetchd:v0.15.2-rc0-8c9efb4-musl`, digest sha256:214f4fec…).
- `version-long.txt` mengonfirmasi wasmd v0.61.11 → fork privat v0.61.17-rc.4, wasmvm v3.0.10-rc.4 → fork privat.
- `FATAL: chain did not start` 13:31:37 UTC. `node.log`: InitGenesis gagal —
  `invalid coin denomination: got afet, expected stake: invalid request`
  (genutil InitGenesis, `fetchd/app/app.go:1078`).
- Penyebab: `run_chain.sh` mendanai akun + gentx dalam `afet` tapi tidak pernah
  mengubah `staking.params.bond_denom` genesis (default `stake`).
- `results.jsonl` 0 byte.

**Wasmer-bench — bug path modul + pipeline menelan exit code:**
- `bench-results.jsonl`, `bench/bench-7.5.0.jsonl`, `bench/bench-7.6.0.jsonl`
  semuanya 0 byte (artefak).
- Penyebab: `run_bench.sh` melakukan `cd bench/bench75` lalu memanggil modul
  sebagai `../modules/*.wasm` (= `bench/modules/`, TIDAK ADA; benar
  `../../modules/`). Biner bench `fs::read(path).expect("read wasm")` panic →
  `cargo run` gagal → TAPI pipeline `cargo run ... | tee` mengembalikan status
  `tee` (= 0), sehingga cabang `|| { echo "BENCH $V FAILED"; ... }` tidak
  pernah jalan dan job "sukses" tanpa data.
- Bug sekunder: echo versi mencetak `7.75.0`/`7.76.0` (kosmetik);
  `cargo-stderr.txt` tidak diunggah sebagai artefak.
- Peringatan deprecasi Node.js 20 pada checkout/upload-artifact muncul di
  kedua job — kosmetik, bukan penyebab gagal.

## Vonis run 1: [U] — TERTAHAN

0 store baseline/trigger dieksekusi, 0 `compile_ms` terukur — run ini memberi
**0 bukti** ke arah CONFIRM maupun GUGUR. H-FD-01 TETAP [U]; tally pass-1
tidak berubah. Sisa budget 2 run dari maks 3. Run 2 TIDAK di-trigger otomatis;
menunggu keputusan koordinator atas perbaikan skrip.

## Perbaikan yang diusulkan untuk run 2 (BELUM dikerjakan)

1. `run_chain.sh` §2: sesudah `fetchd init`, set `staking.params.bond_denom`
   = `afet` di `genesis.json` (python3 json, SEBELUM `collect-gentxs`) +
   `mint.params.mint_denom`, `gov.params.min_deposit[0].denom`,
   `crisis.constant_fee.denom` = `afet` untuk konsistensi.
2. `run_bench.sh`: path modul `../modules/` → `../../modules/`; perbaiki echo
   versi; `set -o pipefail` atau cek `${PIPESTATUS[0]}` agar gagalnya
   `cargo run` benar-benar menggagalkan job; unggah `cargo-stderr.txt` kedua
   bench sebagai artefak.
3. Sesudah perbaikan: commit + push ke `main`, verifikasi remote HEAD, baru
   trigger run 2.

## Berkas di folder ini

- `chain-job-log-failed.txt` — log lengkap job chain-test (gagal)
- `bench-job-log.txt` — log lengkap job wasmer-bench
- `chain-test-results/` — artefak chain-test (`node.log`, `results.jsonl` 0 byte, `version-long.txt`)
- `wasmer-bench-results/` — artefak bench (`bench-results.jsonl` 0 byte + `bench/bench-7.5.0.jsonl` + `bench/bench-7.6.0.jsonl`, semua 0 byte)
