# Run 2 — H-FD-01 PoC — 8 Des 2026 ~20:49–20:56 WIB — [U] TERTAHAN (chain leg lengkap & cepat; bench leg gagal setup)

**Trigger:** perintah user 8 Des ~20:46 WIB (tap "Perbaiki + trigger run 2 PoC"). Perbaikan commit `54b0b82` (local HEAD = remote HEAD, terverifikasi sebelum trigger). **Run:** https://github.com/solpret/fetchd-hfd01-poc-2026-12-08/actions/runs/48074424307 — ID 48074424307, `workflow_dispatch` max_size=L, durasi total 6m41s, status akhir **success** (WATCH_EXIT=0). "Success" di sini artinya kedua job selesai tanpa error job — BUKAN vonis hipotesis (bench memberi 0 data, lihat bawah).

## Perbaikan yang diterapkan di run 2 (commit 54b0b82)

1. `run_chain.sh`: denom genesis → `afet` (`staking`/`mint`/`gov`/`crisis`) sebelum `collect-gentxs` + verifikasi grep `bond_denom`.
2. `run_bench.sh`: path modul → `../../modules/`; echo versi memakai `$V`; `set -o pipefail` + guard output kosong (fail closed).
3. Workflow: unggah `cargo-stderr.txt` kedua bench sebagai artefak.
4. Verifikasi lokal sebelum push: `bash -n` kedua skrip; snippet Python diuji pada mock genesis (5 kemunculan `afet`); path `../../modules/` terverifikasi dari `bench/bench75`; perilaku `pipefail` diuji (tanpa pipefail kegagalan ditelan diam-diam, dengan pipefail diteruskan).

Semua perbaikan bekerja — sebagai diagnostik (lihat bawah).

## Hasil per job

### chain-test — SUKSES 1m15s, 10/10 store INCLUDED, semua cepat

- `bond_denom=afet OK` (log 13:50:05 UTC); chain up at height 2 (13:50:18 UTC).
- Biner = biner live persis (`version-long.txt`: wasmd v0.61.11 → `fetchai/cosmos-wasmd-priv-dec-1-2026@v0.61.17-rc.4`; wasmvm v3.0.10-rc.4 → `fetchai/cosmos-wasmvm-priv-dec-1-2026/v3@v3.0.10-rc.4`). `code_upload_access` live = Everybody (`wasm-params.json`).
- Semua 10 store INCLUDED, heights 3–12 berurutan:

| Store | Bytes | Broadcast wall | Inclusion wall | Block gap | Status |
|---|---|---|---|---|---|
| baseline | 107 | 0,148 dtk | 4,758 dtk | 5,008 dtk | INCLUDED |
| A-S | 1.645 | 0,161 dtk | 4,742 dtk | 5,009 dtk | INCLUDED |
| C-S | 2.413 | 0,156 dtk | 4,741 dtk | 5,008 dtk | INCLUDED |
| B-S | 1.645 | 0,152 dtk | 4,736 dtk | 5,009 dtk | INCLUDED |
| A-M | 15.469 | 0,157 dtk | 4,741 dtk | 5,008 dtk | INCLUDED |
| C-M | 27.759 | 0,152 dtk | 4,776 dtk | 5,008 dtk | INCLUDED |
| B-M | 15.469 | 0,176 dtk | 4,798 dtk | 5,009 dtk | INCLUDED |
| A-L | 55.407 | 0,156 dtk | 4,766 dtk | 5,008 dtk | INCLUDED |
| C-L | 104.559 | 0,165 dtk | 4,776 dtk | 5,010 dtk | INCLUDED |
| B-L | 55.407 | 0,165 dtk | 4,810 dtk | 5,009 dtk | INCLUDED |

- Max inclusion_wall 4,810 dtk; max block_time_gap 5,010 dtk — ambang stall 60 dtk TIDAK tersentuh satu pun. Tidak ada sinyal stall, tidak ada urutan yang berhenti di tengah.
- Node shutdown bersih (`node.log` tail: closing listeners; `leveldb: closed` = normal saat SIGTERM).

### wasmer-bench — job "success" 6m38s, TAPI 0 baris hasil (setup gagal — BUKAN vonis)

- `bench-results.jsonl`, `bench/bench-7.5.0.jsonl`, `bench/bench-7.6.0.jsonl` semuanya **0 byte** (TERVERIFIKASI dari artefak).
- Perbaikan run 2 BEKERJA sebagai diagnostik: log menampilkan eksplisit `BENCH 7.5.0 FAILED (build or run error)` 13:53:14 + `BENCH 7.6.0 FAILED` 13:56:30 (pipefail meneruskan kegagalan cargo; sebelumnya kegagalan ditelan `tee`). `cargo-stderr.txt` KEDUA bench berhasil diunggah (baru di run 2).
- Akar penyebab (TERVERIFIKASI dari `cargo-stderr.txt` kedua bench, IDENTIK modulo versi): error E0277 — `the trait bound wasmer::Engine: From<Singlepass> is not satisfied` di `bench/bench75/src/main.rs:12` (`Store::new(compiler)`). wasmer 7.5.0/7.6.0 TIDAK mengimplementasikan `From<Singlepass>` untuk `Engine` (dengan fitur default); impl `From` yang ada menurut rustc: `EngineBuilder`, `sys::engine::Engine`, `&Engine`, `Cranelift`.

## Koreksi terbuka atas diagnosis run 1

Diagnosis run 1 atas bench 0-byte ("path modul salah → `fs::read` panic") TIDAK LENGKAP. Kode bench TIDAK PERNAH terkompilasi — `cargo run` gagal di COMPILE TIME (E0277) sebelum sempat menjalankan apa pun, jadi panic `fs::read` tidak pernah terjadi di run 1. Dua bug bertumpuk: (1) E0277 (tersembunyi karena `cargo-stderr.txt` tidak diunggah di run 1); (2) path modul salah (akan panic saat runtime seandainya kode terkompilasi). Perbaikan run 2 (path + pipefail + unggah stderr) menyelesaikan bug (2) dan MENGEKSPOS bug (1). Path + pipefail tetap diperlukan; E0277 adalah bug ketiga yang baru terlihat sekarang.

## Vonis run 2: [U] — TERTAHAN (bukan GUGUR, bukan CONFIRM)

- Chain leg = bukti LENGKAP dan PENENTU: biner live persis mengkompilasi ke-10 modul trigger dalam hitungan detik — TIDAK ADA stall. Ini bukti kuat ke arah GUGUR.
- Bench leg = kontrol HILANG (0 data): syarat ketat label "GUGUR already_fixed" (bench 7.5.0 lambat / 7.6.0 cepat) TIDAK TERPENUHI — tanpa kontrol, tidak bisa dibedakan apakah (a) biner live sudah fixed, atau (b) modul trigger terlalu lemah untuk men-stall Singlepass 7.5.0 sekalipun. Modul dibangun mengikuti pola kuadratik GHSA yang terdokumentasi (`gen_wasm.py`: stack dalam D≤2048 × Ends N≤16384, varian A/B/C) — cabang (b) tidak mungkin di atas kertas, tapi TIDAK TERBUKTI tanpa bench. Maka label already_fixed TIDAK BOLEH diklaim; H-FD-01 TETAP [U]; tally pass-1 tidak berubah (1 CONFIRM Low DITAHAN R154, 3 [U]).
- Aturan vonis README: "bench+chain disagreeing without explanation → [U]" — di sini bench tidak memberi data sama sekali (setup gagal), jadi [U] adalah vonis yang jujur. Run 3 TIDAK di-trigger (sesuai perintah tugas: berhenti + laporkan akar penyebab).

## Perbaikan yang diusulkan untuk run 3 (BELUM dikerjakan — butuh keputusan)

1. `bench/bench75/src/main.rs` + `bench/bench76/src/main.rs`: perbaiki konstruksi Store untuk wasmer 7.x — kandidat utama (berdasar help rustc + contoh resmi `wasmer-compiler-singlepass` 7.5.0 yang mengimpor `wasmer::{Store, sys::EngineBuilder}`): bangun engine lewat EngineBuilder, mis. `let engine = Engine::from(EngineBuilder::new(Singlepass::default())); let mut store = Store::new(engine);` — **KONSTRUKTOR `EngineBuilder::new` BELUM TERVERIFIKASI** (docs.rs wasmer 7.5.0 gagal build; contoh dokumen juga memuat `Store::new(compiler)` yang justru ditolak rustc — contoh itu stale). WAJIB dicek kompilasi sebelum/saat run 3; bila `EngineBuilder::new` tidak menerima compiler, alternatif: fitur Cargo `wasmer = { features = ["singlepass"] }` (bila impl `From<Singlepass>` berada di balik feature gate — JUGA BELUM TERVERIFIKASI).
2. Validasi perbaikan dengan `cargo check` SEBELUM trigger run 3 (bila toolchain tersedia) — jangan habiskan budget run terakhir untuk error kompilasi lagi.
3. Sesudah perbaikan: commit + push, verifikasi remote HEAD, baru trigger run 3 (sisa budget 1 run dari maks 3 — TERAKHIR).

## Berkas di folder ini

- `run2-full-log.txt` — log lengkap run (721 baris, kedua job)
- `chain-test-results/` — artefak chain-test (`node.log`, `results.jsonl` 10 baris, `version-long.txt`, `wasm-params.json`)
- `wasmer-bench-results/` — artefak bench (`bench-results.jsonl` 0 byte + `bench/bench-7.5.0.jsonl` + `bench/bench-7.6.0.jsonl` 0 byte + `bench/bench75/cargo-stderr.txt` + `bench/bench76/cargo-stderr.txt` — bukti E0277)
