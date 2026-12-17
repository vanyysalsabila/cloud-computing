# Catatan Bukti Modul 08 — Capstone Cloud-Native

| Hal | Isi |
|---|---|
| Nama | Vany Salsabila Putri |
| NIM | 123450022 |
| Kelompok | `k01` |
| Kasus | Klinik Sehat Lampung (KSL) |
| Repo GitHub (pemilik/nama) | `vanyysalsabila/cloud-computing` |

## Catatan Persiapan

- Versi alat: `koma` **`3.7.0`**, OpenTofu `v1.13.5`, Python `unittest` modul `layanan/` = `4 tests OK` (setelah menetralkan variabel proxy lokal).
- Stack fondasi diperbarui secara lokal (hanya menambahkan izin M08 yang belum ada di Modul 07):
  - `stacks/m00-verifier/izin-m08.tf` (`aws_iam_role_policy.baca_m08`): `Apply complete! Resources: 1 added, 0 changed, 0 destroyed.`
  - `stacks/m00-pipeline/izin-m08.tf` (`aws_iam_role_policy.pipeline_m08` untuk push ECR via OIDC): `Apply complete! Resources: 1 added, 0 changed, 0 destroyed.`
- Fakta kasus **Klinik Sehat Lampung (KSL)** yang dirujuk di Modul 08:
  - **C1**: Pemisahan API pendaftaran & jadwal (*stateless*) dari inti RME, serta antrean & worker notifikasi/hasil lab.
  - **C2**: Puncak pagi harian tajam (**4,7×** beban normal Senin pagi); musim MCU korporat Februari–Maret (±**2.000** peserta/hari); pengingat jadwal serentak pukul **18.00**.
  - **C3**: Skala API pendaftaran `90 → 420 req/detik`; worker notifikasi `30.000 pesan/jam`; rencana 24 server API RME & 70 server cache klinik.
  - **C4**: Rilis fitur baru bertahap di **2 klinik percontohan (~5% trafik)** di luar jam sibuk pagi.
  - **C5**: Cluster platform dipakai bersama **5 tim**; namespace tim platform memiliki kuota sama dengan lab.
  - **C6**: Portal jadwal dokter publik boleh dijalankan di *serverless* publik (Cloud Run), sedangkan API yang menyentuh rekam medis dilarang di serverless publik.
  - **O1 / E4 / E5**: SLA **99,95%** per 30 hari (anggaran galat **21,6 menit**), latensi **p95 < 500 ms**, rasio galat **≤ 0,05%**, kesegaran hasil lab **≤ 10 menit**.

## Catatan Bagian A — Registri dan Image

- `stacks/m08-registri` (`registri.tf`, `backend.hcl`): state S3 `m08/registri.tfstate`. `tofu apply` menghasilkan `Apply complete! Resources: 2 added, 0 changed, 0 destroyed.` (`aws_ecr_repository.api` = `koma-123450022-m08-api` dengan `image_tag_mutability = "IMMUTABLE"`, `scan_on_push = true`, `force_delete = true`, dan `aws_ecr_lifecycle_policy.api` mempertahankan maks. 5 image).
- Workflow pipeline `m08-image` (`.github/workflows/m08.yml` dan salinan pembungkus repo root) membangun & mendorong image **8.0.0** via OIDC `koma-123450022-pipeline`:
  - Run `m08-image #1`: `https://github.com/vanyysalsabila/cloud-computing/actions/runs/49113596394` (`Success`, durasi `49s`, digest `sha256:cc52380ca9a69b10a67093f693ab462d91095c2234a6a7b6ee9dd40161107058`, ukuran terkompresi `62.339.019` byte).
- Verifikasi `aws ecr describe-images --repository-name koma-123450022-m08-api`: tag `["8.0.0"]`, tercatat dalam `image_pushed_at`, pemindaian `scan_on_push` aktif tanpa temuan kritis penghambat praktikum.

## Catatan Bagian B — Layanan di ECS

- `stacks/m08-layanan` (`main.tf`, `ecs.tf`, `alb.tf`, `skala.tf`, `outputs.tf`, `tests/m08.tftest.hcl`):
  - `tofu fmt -check -recursive` & `tofu validate`: lulus; `tofu test`: **`6 passed, 0 failed`**.
  - Apply awal (`8.0.0`, `cost_center = "CC-210"`, `data_class = "rahasia"`, memanggil modul `../../modules/antrean-arsip` pada jalur `prod` dengan `dengan_dlq = true`, `ukuran = "sedang"`): **`Apply complete! Resources: 33 added, 0 changed, 0 destroyed.`** dalam **`2 menit 35,67 detik`**.
  - ALB #1: `http://koma-123450022-m08-1483776790.ap-southeast-2.elb.amazonaws.com` (ARN akhiran `1883295f4c2e8c7c`).
  - Bucket arsip: `koma-123450022-m08-prod-arsip-<akun>`.
- `koma sehat`: **`SEHAT setelah 7.2 detik: {'status': 'ok'}`**.
- `koma pesan <alb_url> --jumlah 3`: `3/3` diterima status `202` versi `8.0.0` (`P-4492654fa023`, `P-d844ed83c724`, `P-2e770affa0ff`).
- Verifikasi arsip & log:
  - Objek S3: `arsip/2026-12-13/P-4492654fa023.json` (`155` byte).
  - Log Lambda `/aws/lambda/koma-123450022-m08-prod-pengarsip`: `2026-12-13T13:15:24.019000+00:00 ... {"arsip": "arsip/2026-12-13/P-4492654fa023.json"}` (Duration `1392.36 ms`, Init `268.98 ms`, Max Memory `92 MB / 256 MB`).
- **Potret 1 (`2026-12-13T13:16:13Z` / `20:16:13 WIB`)**: `10/15 LULUS` (`registri_ecr`, `layanan_stabil` `8.0.0` 1 task, `lb_sehat`, `skala_otomatis`, `pesanan_terarsip`, `image_dari_pipeline` [CloudTrail `CompleteLayerUpload, InitiateLayerUpload, PutImage`], `dikelola_kode`, `tag_pemilik`, `nama_konvensi`, `tanpa_instance_liar`).

## Catatan Bagian C — Skala Otomatis

- Uji beban `koma beban`:
  - Run 1 (`/hitung?n=300000`, 4 pekerja, 240 dtk): **`Permintaan 2545, gagal 2, p50 300 ms, p95 925 ms`** (durasi `245.2 dtk`).
  - Run 2 (`/hitung?n=500000`, 6 pekerja, 180 dtk): **`Permintaan 1910, gagal 10, p50 480 ms, p95 873 ms`**.
- Linimasa skala otomatis:
  - Menit `0–3`: `desiredCount = 1`, `runningCount = 1`; CloudWatch `AlarmHigh` melewati target 50% selama 3 titik data 1-menit berurutan (`54.53%` pukul `13:17 UTC`, `55.27%` pukul `13:18 UTC`, `59.13%` pukul `13:19 UTC`).
  - Pukul **`20:22:08+07:00`**: aktivitas auto scaling `0014bb4e-f115-447c-972d-03998f9d50db` menaikkan `desiredCount` stabil menjadi `2`.
  - Pukul **`20:23:01 WIB`**: `desiredCount = 2`, `runningCount = 2`, `pending = 0`, dan 2 target ALB berstatus `healthy`.
- **Potret 2 (`2026-12-13T13:23:57Z` / `20:23:57 WIB`)**: **`skala_keluar` LULUS** (`desired: 2`, `running: 2`, `11/15 LULUS`).

## Catatan Bagian D — Canary dan Promosi

- **Rilis `8.1.0` lewat PR #3**: `https://github.com/vanyysalsabila/cloud-computing/pull/3` (branch `modul-08-810`, commit merge `ddddd94` menambahkan `"build": "canary-8.1"` pada `/versi` dan memperbarui `layanan/VERSI` menjadi `8.1.0`).
- **Run `m08-image #2` (`8.1.0`)**: `https://github.com/vanyysalsabila/cloud-computing/actions/runs/49115268303` (`Success`, durasi `39s`, digest `sha256:299a1f88e7671a4aba999f66ce2c12f82a1bf678d1a90310bac4648fffdecc69`).
- **Apply Canary `8.1.0` (`bobot_canary = 20`)**: `Plan: 3 to add, 1 to change, 0 to destroy.` (membuat task def, target group, dan ECS service `canary`, serta memperbarui listener HTTP dengan pembagian bobot 80/20).
- **Ringkasan `koma probe` (`240s`, interval `0.5s`, `.koma/probe-m08.json`)**:
  - `sampel: 475`, `gagal: 7` (6 kegagalan `503` transien pada detik 42,4–71,6 saat task canary booting + 1 koneksi timeout awal), `jeda_terpanjang_detik: 1.5`, `versi: {"8.0.0": 408, "8.1.0": 60}`, `alih_pada_detik: 72.6`.
- **Potret 3 (`2026-12-13T13:33:12Z` / `20:33:12 WIB`)**: **`canary_berbobot` LULUS**, **`Latihan lulus: True`**, **`skor_latihan: 1.0`** (`stabil 8.0.0 bobot 80`, `canary 8.1.0 bobot 20`, `12/15 LULUS`).
- **Promosi `8.1.0` ke `stabil` & perbaikan dua langkah `alb.tf` (commit `3647335`)**:
  - Penghapusan blok canary dalam satu langkah awalnya memicu galat ELBv2 `ResourceInUse: Target group ... is currently in use by a listener or rule` karena OpenTofu mencoba menghapus `aws_lb_target_group.api["canary"]` sebelum memodifikasi listener.
  - Perbaikan permanen di `alb.tf` menggunakan `for_each` dinamis listener `{ for k, v in local.jalur : k => v if k == "stabil" || var.bobot_canary > 0 }` dengan alur promosi dua langkah (`-target=aws_lb_listener.http` pada `bobot_canary = 0`, lalu `apply` penuh untuk menghapus service & TG canary serta mempromosikan `versi_stabil = "8.1.0"`). Verifikasi `curl <alb_url>/versi` mengembalikan `{"versi": "8.1.0", "peran": "stabil", ..., "build": "canary-8.1"}`.
- **Potret 4 (`2026-12-17T16:35:22Z` / `2026-12-17 23:35:22 WIB`)**: **`canary_dipromosikan` LULUS** (`layanan stabil` melayani `8.1.0` tanpa bobot canary). *(Catatan: cek `pesanan_terarsip` pada Potret 4 sempat kosong karena retensi lifecycle S3 1 hari dari 13 Desember telah kedaluwarsa sesudah 4 hari; diuji ulang penuh pada Bagian E sehingga Potret 6 meluluskan seluruh 9 cek aktif.)*

## Catatan Bagian E — Bangun Ulang dari Nol

- **Destroy `stacks/m08-layanan`** (menjaga `stacks/m08-registri` dan state remote tetap utuh): `Destroy complete! Resources: 33 destroyed.` dalam **`3 menit 47,49 detik`** (`227,49 dtk`).
- **Potret 5 (`2026-12-17T16:41:33Z` / `2026-12-17 23:41:33 WIB`)**: **`kosong, 0 instance`** (`aktif: false`).
- **Rebuild dari nol `stacks/m08-layanan`** (`cidr_saya` diperbarui ke IP baru `103.47.134.24/32`, `versi_stabil = "8.1.0"`):
  - `tofu apply`: **`Apply complete! Resources: 33 added, 0 changed, 0 destroyed.`** dalam **`2 menit 35,43 detik`** (`155,43 dtk`).
  - ALB #2 (baru): `http://koma-123450022-m08-567075521.ap-southeast-2.elb.amazonaws.com` (ARN akhiran `a541445f4cdf054e`, berbeda dari ALB #1 `1883295f4c2e8c7c`).
  - `koma sehat`: **`SEHAT setelah 22.6 detik: {'status': 'ok'}`** (`22,68 dtk` wall clock).
  - **Total waktu bangun ulang (`apply + sehat`)**: **`2 menit 58,1 detik`** (`178,11 dtk`), dan total siklus penuh (`destroy + apply + sehat`) = **`6 menit 45,6 detik`**.
- **Pesanan uji pada stack baru**: `koma pesan` mengirim 2 pesanan yang diterima API (`202`, `8.1.0`): `P-1c29f1311c0e` dan `P-244004e012ee` (satu panggilan awal sempat timeout saat koneksi `boto3` dingin pertama kali sebelum berhasil pada panggilan berikutnya).
- **Potret 6 (`2026-12-17T16:50:24Z` / `2026-12-17 23:50:24 WIB`)**: **`14/15 LULUS`** (`bangun_ulang` **LULUS**, `pesanan_terarsip` **LULUS** `2 objek di arsip/`, `dikelola_kode` `28 resource`, seluruh 9 cek aktif & seluruh cek riwayat kecuali `bersih_akhir` LULUS, `Latihan lulus: True`).
- **Yang tidak ikut dibangun ulang** saat `stacks/m08-layanan` di-destroy dan dibangun ulang: (1) repositori ECR `koma-123450022-m08-api` (`stacks/m08-registri`) beserta image `8.0.0` & `8.1.0`; (2) bucket state remote `koma-123450022-tfstate-<akun>` (`m00-state`); (3) stack fondasi akun (`m00-anggaran`, `m00-verifier`, `m00-pagar`, `m00-pipeline`); dan (4) seluruh data objek S3 arsip maupun pesan antrean yang ada sebelumnya ikut hilang saat bucket/antrean lama dihancurkan bersama `stacks/m08-layanan`.

## Catatan Bagian F — Penutup

- `tofu -chdir=stacks/m08-layanan destroy -auto-approve`: `Destroy complete! Resources: 33 destroyed.`
- **Potret 7 (`2026-12-17T16:56:00Z` / `2026-12-17 23:56:00 WIB`)**: **`15/15 LULUS`**, `Latihan lulus: True`, **`Tugas lulus: True`**, `bersih_akhir` **LULUS** (`potret terakhir: tanpa layanan, ALB, dan jalur pesanan m08`), `kosong, 0 instance`.
- Berkas bukti `.koma/bukti-m08-lokal.json` disalin utuh (*verbatim*) ke `bukti/bukti-m08.json`.
- `koma sisa`: `Instance tanpa tag managed-by: 0`, `Snapshot sisa AMI: 0`, `Resource bertag kursus=komputasi-awan: 15` terdiri dari 1 repo ECR `koma-123450022-m08-api` (sengaja dipertahankan hingga tugas dinilai/dikumpulkan sebelum dihancurkan), 4 revisi task definition ECS berstatus `INACTIVE`, serta cache sementara Resource Groups Tagging API untuk cluster/service ECS & 8 rule SG yang baru saja dihapus di `tofu destroy`. (`stacks/m08-registri` akan segera di-destroy setelah pengumpulan Tugas Modul 08.)

## Langkah dan bukti

| Waktu (WIB) | Perintah atau run | Hasil singkat |
|---|---|---|
| 2026-12-13 20:03 | `tofu -chdir=stacks/m08-registri apply` | `2 added`: ECR `koma-123450022-m08-api` (`IMMUTABLE`, `scan_on_push = true`) |
| 2026-12-13 20:04 | GitHub Actions `m08-image #1` (`49113596394`) | `Success` (`49s`), image `8.0.0` di ECR |
| 2026-12-13 20:10 | `tofu -chdir=stacks/m08-layanan test && apply` | `6 passed`; `33 added` (`2m 35.67s`), ALB #1 aktif |
| 2026-12-13 20:15 | `koma sehat` & `koma pesan --jumlah 3` | Sehat `7.2s`; 3 pesanan `202` (`P-4492654fa023` terarsip `155 B` di S3) |
| 2026-12-13 20:16 | `koma cek m08 --lokal` (Potret 1) | `10/15 LULUS` (layanan `8.0.0`, 1 task, CloudTrail pipeline terverifikasi) |
| 2026-12-13 20:16–20:23 | `koma beban` (Run 1 & Run 2) | `AlarmHigh` `54.53%/55.27%/59.13%` → skala ke `2` task pada `20:22:08 WIB` |
| 2026-12-13 20:23 | `koma cek m08 --lokal` (Potret 2) | **`skala_keluar` LULUS** (`desired: 2, running: 2`) |
| 2026-12-13 20:27 | PR #3 (`modul-08-810`) & `m08-image #2` (`49115268303`) | `Success` (`39s`), image `8.1.0` di ECR |
| 2026-12-13 20:28–20:32 | `tofu apply` (`bobot_canary = 20`) & `koma probe` | `475` sampel, `408` (`8.0.0`), `60` (`8.1.0`), alih pada `72.6s` |
| 2026-12-13 20:33 | `koma cek m08 --lokal` (Potret 3) | **`canary_berbobot` LULUS**, `Latihan lulus: True` |
| 2026-12-13 20:47 | Promosi 2 langkah `8.1.0` + perbaikan `alb.tf` (`3647335`) | `/versi` → `{"versi": "8.1.0", "peran": "stabil", "build": "canary-8.1"}` |
| 2026-12-17 23:35 | `koma cek m08 --lokal` (Potret 4) | **`canary_dipromosikan` LULUS** |
| 2026-12-17 23:40 | `time tofu -chdir=stacks/m08-layanan destroy` & Potret 5 | `33 destroyed` (`3m 47.49s`); Potret 5 (`23:41:33 WIB`) kosong |
| 2026-12-17 23:46 | `time tofu apply` & `time koma sehat` + `koma pesan` | `33 added` (`2m 35.43s`), sehat `22.6s`, total rebuild `2m 58.1s`; 2 pesanan (`202`) |
| 2026-12-17 23:50 | `koma cek m08 --lokal` (Potret 6) | **`14/15 LULUS`** (`bangun_ulang` & `pesanan_terarsip` LULUS) |
| 2026-12-17 23:54 | `tofu -chdir=stacks/m08-layanan destroy` | `33 destroyed` (kecuali `m08-registri`) |
| 2026-12-17 23:56 | `koma cek m08 --lokal` (Potret 7) & `koma sisa` | **`15/15 LULUS`**, `Latihan lulus: True`, **`Tugas lulus: True`** |
