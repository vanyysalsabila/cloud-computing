# Catatan Bukti Modul 07 — Governance, Integrasi, dan Pipeline

| Hal | Isi |
|---|---|
| Nama | Vany Salsabila Putri |
| NIM | 123450022 |
| Kelompok | `k01` |
| Kasus | Klinik Sehat Lampung (KSL) |
| Repo GitHub (pemilik/nama) | `vanyysalsabila/cloud-computing` |

## Catatan Persiapan

- Versi `koma`: `3.7.0`, OpenTofu: `v1.13.5`, Conftest: `0.71.1` (`OPA 1.21.1`).
- Bucket S3 state: `koma-123450022-tfstate-<akun>`.
- Stack `m00-verifier`: `izin-m07.tf` (`aws_iam_role_policy.baca_m07`) diterapkan dengan `Apply complete! Resources: 1 added, 0 changed, 0 destroyed.`
- Fakta kasus KSL yang dipakai:
  - **G1**: `CC-110` Layanan Klinis (RME), `CC-120` Lab, `CC-210` Keuangan dan Klaim, `CC-310` Analytics & Mutu, `CC-900` Platform TI bersama.
  - **G2**: lingkungan `dev`, `staging`, `prod`.
  - **G4**: label wajib `owner`, `env` (`lingkungan`), `cost-center`, `data-class`; `rahasia` hanya di `prod` & private cloud; ukuran `prod` minimal `sedang`.
  - **H3**: event hasil lab diterbitkan ke topik untuk banyak konsumen; **H4**: retensi bisnis 10 tahun vs bucket lab sandbox 7 hari; **H6**: perubahan lifecycle manual menghapus 9 hari arsip (`make changes using only the automated process`).

## Catatan Bagian A — Modul dan Lingkungan Dev

- Plan `dev` (`env/dev.tfvars`, `env/dev.backend.hcl`): `Plan: 14 to add, 0 to change, 0 to destroy.` (`penerap = "lokal"` saat Bagian A; `dlq` tidak dibuat).
- Pengiriman uji `koma kirim dev --jumlah 5`: menghasilkan 5 objek arsip di `s3://koma-123450022-m07-dev-arsip-<akun>/arsip/2026-12-02/P-20261202063512-001.json` s.d. `005.json` (`148` byte per objek).
- Potret 1 (`13:38` WIB / `2026-12-02T06:38:15Z`): `label_wajib`, `rahasia_hanya_prod`, `alur_terhubung`, `arsip_terisi` (`dev: 5 objek di arsip/`), `dikelola_kode`, `tag_pemilik`, `nama_konvensi`, `tanpa_instance_liar` **LULUS**; `dua_lingkungan` menunggu `prod`.

## Catatan Bagian B — Prod dari Kode yang Sama

- Dua key state di bucket `koma-123450022-tfstate-<akun>`:
  - `m07/dev.tfstate` (`26.665` byte)
  - `m07/prod.tfstate` (`28.551` byte)
- Plan `prod` (`env/prod.tfvars`: `cost_center = "CC-210"`, `data_class = "rahasia"`, `ukuran = "sedang"`, `retensi_hari = 7`, `dengan_dlq = true`, `anggaran_usd = 5`): `Plan: 15 to add, 0 to change, 0 to destroy.` (`1` resource tambahan dibanding `dev` adalah `module.jalur.aws_sqs_queue.gagal[0]`).
- Perbedaan utama `dev` vs `prod`: memori `128` MB vs `256` MB, DLQ `tidak` vs `koma-123450022-m07-prod-gagal`, retensi `1` hari vs `7` hari, `cost-center` `CC-101` vs `CC-210`, `data-class` `internal` vs `rahasia`, budget `2.0` USD vs `5.0` USD.
- Pengiriman uji `koma kirim prod --jumlah 5`: 5 objek arsip muncul di `s3://koma-123450022-m07-prod-arsip-<akun>/arsip/2026-12-02/P-20261202064244-001.json` s.d. `005.json` (`149` byte).
- Potret 2 (`13:44` WIB / `2026-12-02T06:44:07Z`): `dua_lingkungan`, `alur_terhubung`, `arsip_terisi` (`5` objek dev & `5` objek prod), `anggaran_lingkungan` **LULUS** → **`Latihan lulus: True`**.

## Catatan Bagian C — Tata Kelola Tiga Lapis

- **Lapis 1 (Variabel & `check` OpenTofu)**:
  - Menguji `tofu plan -var-file=env/dev.tfvars -var="data_class=rahasia"`: `Error: Invalid value for variable ... Data rahasia hanya boleh di lingkungan prod (G4).`
  - Menguji `tofu plan -var-file=env/prod.tfvars -var="dengan_dlq=false"`: memicu peringatan `Warning: Check block assertion failed ... on main.tf line 35, in check "prod_tangguh"`.
- **Lapis 2 (`tofu test` mock provider)**: `tofu -chdir=stacks/m07-integrasi test` → **`Success! 6 passed, 0 failed.`** (`dev_kecil_tanpa_dlq`, `prod_dari_kode_yang_sama`, `rahasia_di_dev_ditolak`, `pusat_biaya_tak_sah`, `ukuran_di_luar_preset`, `prod_tanpa_dlq_diperingatkan`).
- **Lapis 3 (Gerbang kebijakan Conftest, `--namespace m07`)**:
  - Plan `dev` dan plan `prod` masing-masing lulus **`11 tests, 11 passed, 0 warnings, 0 failures, 0 exceptions`**.
  - Plan negatif `prod` tanpa DLQ (`prod-nodlq.plan.json`) ditolak: `FAIL - prod-nodlq.plan.json - m07 - module.jalur.aws_sqs_queue.antrean: antrean prod (koma-123450022-m07-prod-antrean) wajib disertai antrean DLQ (-gagal)` (`1 failure`).
- **Showback**: `koma showback` (`m07`) mencatat `dev` (`CC-101`, `internal`, 6 resource), `prod` (`CC-210`, `rahasia`, 7 resource termasuk DLQ), dan `Tak bertuan (tanpa cost-center): 0`. `koma showback semua` mencatat `3` tak bertuan (`2` kunci KMS `m05` `PendingDeletion` + bucket `tfstate`).

## Catatan Bagian D — Integrasi dan Kegagalan

- `koma kirim prod --rusak 1` dan `koma kirim dev --rusak 1` (masing-masing 5 pesanan sah + 1 rusak dalam batch).
- **Prod**: 5 pesan sah terarsip di `arsip/2026-12-02/P-20261202064446-001..005.json`, sedangkan pesan rusak `messageId` `ff8b40e5-1b88-40d6-a7c3-a63ae6db53ac` (`field hilang: id_pesanan`) dicoba ulang tepat **3 kali** berselang 30 detik (`13:44:49.342`, `13:45:19.354`, `13:45:49.356` WIB) lalu masuk ke DLQ `koma-123450022-m07-prod-gagal` (`ApproximateNumberOfMessages = 1`).
- **Dev**: pesan rusak `messageId` `25a4d8c9-3a0a-445b-960c-1f202e0610e7` dicoba ulang **terus-menerus setiap 30 detik** (`13:44:54.562`, `13:45:24.572`, `13:45:54.567`, `13:46:24.574` WIB, >10 kali) karena tanpa DLQ.
- Potret 3 (`14:23` WIB / `2026-12-02T07:23:16Z`): `13/16` cek lulus (`dlq_menangkap` **LULUS**: `DLQ prod memuat 1 pesan`).

## Catatan Bagian E — Identitas Pipeline

- `stacks/m00-pipeline` diterapkan lokal (`Apply complete! Resources: 3 added, 0 changed, 0 destroyed.`):
  - `oidc_provider_arn = "arn:aws:iam::<akun>:oidc-provider/token.actions.githubusercontent.com"`
  - `role_arn = "arn:aws:iam::<akun>:role/koma-123450022-pipeline"` (`sub` dikunci hanya ke `repo:vanyysalsabila/cloud-computing:ref:refs/heads/main` dan `repo:vanyysalsabila/cloud-computing:pull_request`).
- Run pertama saat push ke `main`: `https://github.com/vanyysalsabila/cloud-computing/actions/runs/46835301059` (job `uji (tanpa AWS)` **success**; job `rencana-dan-terapkan` menunggu konfigurasi variabel repo `AWS_ROLE_ARN`, `KOMA_NIM`, `KOMA_KELOMPOK`).
- *(Menunggu variabel repo Actions dipasang untuk melanjutkan Bagian E/F/G lewat GitHub Actions OIDC.)*

## Catatan Bagian F — Hanya Lewat Pipeline

- *(Akan diisi setelah run PR gagal gerbang, run terapkan `dev` dan `prod` oleh GitHub Actions, serta verifikasi `diterapkan_pipeline` & `jejak_cloudtrail`.)*

## Catatan Bagian G — Bongkar

- Pembongkaran sementara stack lokal sebelum pipeline-only: `prod` (`15 destroyed`) dan `dev` (`14 destroyed`) dibongkar bersih (`EventSourceMappings: []`).
- *(Akan dilengkapi setelah pembongkaran akhir pasca-pipeline, potret bersih 16/16, dan `koma sisa`.)*

## Langkah dan bukti

| Waktu (WIB) | Perintah atau run | Hasil singkat |
|---|---|---|
| 13:27 | `tofu -chdir=stacks/m07-integrasi test` | `6 passed, 0 failed` |
| 13:34 | `tofu apply dev.tfplan` + `conftest` | `11 passed`; `Apply complete! Resources: 14 added` |
| 13:38 | `koma cek m07 --lokal` (Potret 1) | `dev` aktif + 5 objek arsip di S3 |
| 13:42 | `tofu apply prod.tfplan` + `conftest` | `11 passed` (`prod-nodlq` ditolak 1 gagal); `15 added` |
| 13:44 | `koma cek m07 --lokal` (Potret 2) | `Latihan lulus: True`; `showback` 0 tak bertuan (`m07`) |
| 13:45 | `tofu -chdir=stacks/m00-pipeline apply` | `3 added` (`role_arn` OIDC pipeline) |
| 14:23 | `koma cek m07 --lokal` (Potret 3) | `13/16` lulus (`dlq_menangkap`: `DLQ prod memuat 1 pesan`) |
| 14:30 | `tofu destroy` (`prod` & `dev` lokal) | `15 destroyed`, `14 destroyed`; siap pipeline-only |
| 14:45 | GitHub Actions run `46835301059` | Job `uji` lulus; job OIDC menunggu variabel repo GitHub |
