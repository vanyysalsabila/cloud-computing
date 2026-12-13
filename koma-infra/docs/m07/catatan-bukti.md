# Catatan Bukti Modul 07 — Governance, Integrasi, dan Pipeline

| Hal | Isi |
|---|---|
| Nama | Vany Salsabila Putri |
| NIM | 123450022 |
| Kelompok | `k01` |
| Kasus | Klinik Sehat Lampung (KSL) |
| Repo GitHub (pemilik/nama) | `vanyysalsabila/cloud-computing` |

## Catatan Persiapan

- Versi `koma`: `3.7.0`, OpenTofu: `v1.13.5` (lokal) / `1.12.6` (CI), Conftest: `0.71.1` (`OPA 1.21.1`).
- Bucket S3 state: `koma-123450022-tfstate-<akun>`.
- Stack `m00-verifier`: `izin-m07.tf` (`aws_iam_role_policy.baca_m07`) diterapkan dengan `Apply complete! Resources: 1 added, 0 changed, 0 destroyed.`
- Fakta kasus KSL yang dipakai:
  - **G1**: `CC-110` Layanan Klinis (RME), `CC-120` Lab, `CC-210` Keuangan dan Klaim, `CC-310` Analytics & Mutu, `CC-900` Platform TI bersama.
  - **G2**: lingkungan `dev`, `staging`, `prod`.
  - **G3**: anggaran TI Rp 210 juta/bulan (cloud publik maks Rp 35 juta); insiden kenaikan tagihan uji coba 55% tanpa pemilik.
  - **G4**: label wajib `owner`, `env` (`lingkungan`), `cost-center`, `data-class`; `rahasia` hanya di `prod` & private cloud; ukuran `prod` minimal `sedang`.
  - **G5/G6**: Koma Lab (private cloud) + 1 cloud publik (GCP region Jakarta); kekhawatiran *lock-in* arsip 25 tahun & biaya *egress*.
  - **H1/H3/H4/H6**: RME tetap on-premises; event hasil lab diterbitkan ke topik untuk banyak konsumen; retensi bisnis 10 tahun vs bucket lab sandbox 7 hari; perubahan lifecycle manual menghapus 9 hari arsip (`make changes using only the automated process`).

## Catatan Bagian A — Modul dan Lingkungan Dev

- Plan `dev` awal (`env/dev.tfvars`, `env/dev.backend.hcl`): `Plan: 14 to add, 0 to change, 0 to destroy.` (`penerap = "lokal"` saat Bagian A; `dlq` tidak dibuat).
- Pengiriman uji `koma kirim dev --jumlah 5`: menghasilkan 5 objek arsip di `s3://koma-123450022-m07-dev-arsip-<akun>/arsip/2026-12-02/P-20261202063512-001.json` s.d. `005.json` (`148` byte per objek).
- Potret 1 (`2026-12-02T06:38:15Z`): `label_wajib`, `rahasia_hanya_prod`, `alur_terhubung`, `arsip_terisi` (`dev: 5 objek`), `dikelola_kode`, `tag_pemilik`, `nama_konvensi`, `tanpa_instance_liar` **LULUS**.

## Catatan Bagian B — Prod dari Kode yang Sama

- Dua key state terpisah di bucket `koma-123450022-tfstate-<akun>`:
  - `m07/dev.tfstate` (`26.665` byte pada uji awal)
  - `m07/prod.tfstate` (`28.551` byte pada uji awal)
- Plan `prod` (`env/prod.tfvars`: `cost_center = "CC-210"`, `data_class = "rahasia"`, `ukuran = "sedang"`, `retensi_hari = 7`, `dengan_dlq = true`, `anggaran_usd = 5`): `Plan: 15 to add, 0 to change, 0 to destroy.` (`1` resource tambahan dibanding `dev` adalah `module.jalur.aws_sqs_queue.gagal[0]`).
- Potret 2 (`2026-12-02T06:44:07Z`): `dua_lingkungan`, `alur_terhubung`, `arsip_terisi`, `anggaran_lingkungan` **LULUS** → **`Latihan lulus: True`**.

## Catatan Bagian C — Tata Kelola Tiga Lapis

- **Lapis 1 (Variabel & `check` OpenTofu)**:
  - `tofu plan -var-file=env/dev.tfvars -var="data_class=rahasia"`: ditolak `Error: Invalid value for variable ... Data rahasia hanya boleh di lingkungan prod (G4).`
  - `tofu plan -var-file=env/prod.tfvars -var="dengan_dlq=false"`: memicu `Warning: Check block assertion failed ... on main.tf line 35, in check "prod_tangguh"`.
- **Lapis 2 (`tofu test` mock provider)**: `tofu -chdir=stacks/m07-integrasi test` → **`Success! 6 passed, 0 failed.`**
- **Lapis 3 (Gerbang kebijakan Conftest, `--namespace m07`)**:
  - Plan `dev` dan plan `prod` masing-masing lulus **`11 tests, 11 passed, 0 warnings, 0 failures, 0 exceptions`**.
  - Plan negatif `prod` tanpa DLQ (`prod-nodlq.plan.json`) ditolak: `FAIL - prod-nodlq.plan.json - m07 - module.jalur.aws_sqs_queue.antrean: antrean prod (koma-123450022-m07-prod-antrean) wajib disertai antrean DLQ (-gagal)`.
- **Showback (setelah penyesuaian kasus KSL via PR #2)**:
  - `koma showback`:
    - `dev`: `cost-center = CC-900`, `data-class = internal`, `1 lambda/event-source-mapping, 1 lambda/function, 1 logs/log-group, 1 s3, 1 sns, 1 sqs`
    - `prod`: `cost-center = CC-210`, `data-class = rahasia`, `1 lambda/event-source-mapping, 1 lambda/function, 1 logs/log-group, 1 s3, 1 sns, 2 sqs`
    - `Tak bertuan (tanpa cost-center): 0`

## Catatan Bagian D — Integrasi dan Kegagalan

- Uji lokal awal (`2026-12-02`): `koma kirim prod --rusak 1` dan `koma kirim dev --rusak 1`:
  - **Prod**: 5 pesan sah terarsip, pesan rusak (`ff8b40e5-1b88-40d6-a7c3-a63ae6db53ac`) dicoba ulang tepat **3 kali** berselang 30 detik (`13:44:49.342`, `13:45:19.354`, `13:45:49.356` WIB) lalu masuk DLQ `koma-123450022-m07-prod-gagal`.
  - **Dev**: pesan rusak (`25a4d8c9-3a0a-445b-960c-1f202e0610e7`) berulang terus tiap 30 detik karena tanpa DLQ.
- Uji ulang pasca-pipeline (`2026-12-13`): `koma kirim dev --jumlah 3` (`5ff62695-...`, `06062f00-...`, `e7e4e8a7-...`) dan `koma kirim prod --jumlah 3 --rusak 1` (`514187d7-...`, `9544884d-...`, `277a13f1-...`, pesan rusak `718d6742-dad4-5f98-a12a-04da560f0fc9`). Setelah >15 menit, `dlq_menangkap` **LULUS**: `DLQ prod memuat 1 pesan`.

## Catatan Bagian E — Identitas Pipeline

- `stacks/m00-pipeline` diterapkan (`oidc_provider_arn = "arn:aws:iam::<akun>:oidc-provider/token.actions.githubusercontent.com"`, `role_arn = "arn:aws:iam::<akun>:role/koma-123450022-pipeline"`).
- Variabel GitHub Actions yang dipasang di `vanyysalsabila/cloud-computing` (tanpa secret AWS): `AWS_ROLE_ARN`, `KOMA_NIM = 123450022`, `KOMA_KELOMPOK = k01`.
- Penyesuaian OIDC (`pipeline.tf`): GitHub Actions mengirimkan klaim `sub` berformat *uniqueness ID* (`repo:vanyysalsabila@178490090/cloud-computing@1447458569:pull_request` dan `:ref:refs/heads/main`), serta waiter penghapusan event source mapping membutuhkan `lambda:GetEventSourceMapping` pada `Resource: *`; keduanya diperbaiki pada `stacks/m00-pipeline/pipeline.tf` tetap tanpa wildcard aksi (`*` / `lambda:*`).
- Run awal sebelum variabel dipasang: `https://github.com/vanyysalsabila/cloud-computing/actions/runs/46835301059` (`uji` lulus, job OIDC gagal karena variabel belum diisi).

## Catatan Bagian F — Hanya Lewat Pipeline

- **PR #1 (ditahan gerbang Conftest, ditutup tanpa merge):**
  - PR: `https://github.com/vanyysalsabila/cloud-computing/pull/1` (branch uji `uji-gerbang-m07` dengan `timeout = 45` pada Lambda).
  - Run: `https://github.com/vanyysalsabila/cloud-computing/actions/runs/49105146885`
  - Pesan gagal verbatim di langkah `Gerbang kebijakan (Conftest)`:
    `FAIL - stacks/m07-integrasi/rencana.plan.json - m07 - module.jalur.aws_lambda_function.pengarsip: timeout Lambda melebihi batas 30 detik (terpasang 45 detik)` (`11 tests, 10 passed, 0 warnings, 1 failure, 0 exceptions`; langkah `Terapkan` dilewati `0s`).
- **PR #2 (nilai kasus KSL `CC-900` untuk `dev`, lulus gerbang & di-merge):**
  - PR: `https://github.com/vanyysalsabila/cloud-computing/pull/2` (branch `kasus-k01-m07`, mengubah `dev.tfvars` ke `cost_center = "CC-900"` sesuai G1 KSL).
  - Run PR: `https://github.com/vanyysalsabila/cloud-computing/actions/runs/49106628089` (`uji` lulus 20 dtk; `rencana, gerbang, tanpa terapkan (dev)` lulus 28 dtk; di-merge ke `main` pada commit `0260059`).
- **Run `terapkan` `dev` (otomatis setelah merge ke `main`):**
  - Run: `https://github.com/vanyysalsabila/cloud-computing/actions/runs/49106745451`
  - Hasil: Conftest `11 tests, 11 passed`, `Apply complete! Resources: 14 added, 0 changed, 0 destroyed.`
- **Run `terapkan` `prod` (manual `workflow_dispatch`):**
  - Run: `https://github.com/vanyysalsabila/cloud-computing/actions/runs/49107102238`
  - Hasil: Conftest `11 tests, 11 passed`, `Apply complete! Resources: 15 added, 0 changed, 0 destroyed.`
- **Potret 4 (`2026-12-13T12:24:27Z`, 15 menit pasca-`koma kirim`):**
  - `15/16` cek **LULUS**: `diterapkan_pipeline` (`dev dan prod pernah hidup bersamaan, seluruhnya diterapkan pipeline`), `dlq_menangkap` (`DLQ prod memuat 1 pesan`), `jejak_cloudtrail` (`CloudTrail: CreateEventSourceMapping20150331, CreateFunction20150331, CreateQueue, CreateTopic oleh role pipeline`); hanya `bersih_akhir` menunggu pembongkaran.

## Catatan Bagian G — Bongkar

- **Run `bongkar` `prod` (manual `workflow_dispatch`):**
  - Run #6 (`https://github.com/vanyysalsabila/cloud-computing/actions/runs/49109218302`): menghancurkan 8 resource awal sebelum gagal `AccessDeniedException` pada `lambda:GetEventSourceMapping` (`Resource: *`). Setelah izin ditambahkan di `m00-pipeline/pipeline.tf`, Run #7 (`https://github.com/vanyysalsabila/cloud-computing/actions/runs/49109724309`) menyelesaikan sisa **7 resource**: `Apply complete! Resources: 0 added, 0 changed, 7 destroyed.`
- **Run `bongkar` `dev` (manual `workflow_dispatch`):**
  - Run #8 (`https://github.com/vanyysalsabila/cloud-computing/actions/runs/49110041253`): `Apply complete! Resources: 0 added, 0 changed, 14 destroyed.`
- **Potret 5 (`2026-12-13T12:42:48Z`):** **`16/16 LULUS`**, `Latihan lulus: True`, **`Tugas lulus: True`** (`bersih_akhir`: `potret terakhir: tanpa topik, antrean, fungsi, dan bucket m07`).
- **`koma sisa`:** `Resource bertag kursus=komputasi-awan: 0`, `Instance tanpa tag managed-by: 0`, `Snapshot sisa AMI: 0`.

## Langkah dan bukti

| Waktu (WIB) | Perintah atau run | Hasil singkat |
|---|---|---|
| 2026-12-02 13:27 | `tofu -chdir=stacks/m07-integrasi test` | `6 passed, 0 failed` |
| 2026-12-02 13:44 | `koma cek m07 --lokal` (Potret 2) | `Latihan lulus: True` |
| 2026-12-02 14:23 | `koma cek m07 --lokal` (Potret 3) | `13/16` lulus (`dlq_menangkap` lulus) |
| 2026-12-02 14:45 | Run `46835301059` | Job `uji` lulus; OIDC menunggu variabel repo |
| 2026-12-13 18:55 | PR #1 & Run `49105146885` (attempt #2) | Ditahan Conftest (`timeout 45 > 30` dtk); ditutup tanpa merge |
| 2026-12-13 18:58 | PR #2 & Run `49106628089` | `dev.tfvars` `CC-900` lulus gerbang & di-merge (`0260059`) |
| 2026-12-13 19:00 | Run `49106745451` (`terapkan dev`) | `11 passed`; `14 added` dengan `penerap=github-actions` |
| 2026-12-13 19:04 | Run `49107102238` (`terapkan prod`) | `11 passed`; `15 added` dengan `penerap=github-actions` |
| 2026-12-13 19:08 | `koma kirim` (`dev` & `prod`) + `koma showback` | `dev` `CC-900`, `prod` `CC-210`, 0 tak bertuan |
| 2026-12-13 19:24 | `koma cek m07 --lokal` (Potret 4) | `15/16` lulus (`diterapkan_pipeline`, `dlq_menangkap`, `jejak_cloudtrail`) |
| 2026-12-13 19:33 | Run `49109724309` (`bongkar prod`) | `0 added, 0 changed, 7 destroyed` (melanjutkan `49109218302`) |
| 2026-12-13 19:35 | Run `49110041253` (`bongkar dev`) | `0 added, 0 changed, 14 destroyed` |
| 2026-12-13 19:42 | `koma cek m07 --lokal` (Potret 5) & `koma sisa` | **`16/16 LULUS` (`Tugas lulus: True`)**; `0` resource tersisa |
