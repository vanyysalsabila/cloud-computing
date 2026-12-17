# Laporan Akhir Kelompok — Platform Cloud Klinik Sehat Lampung

| Hal | Isi |
|---|---|
| Kelompok | `k01` |
| Kasus | Klinik Sehat Lampung (KSL) |
| Anggota (NIM — nama — repo `koma-infra`) | `123450022` — Vany Salsabila Putri — `https://github.com/vanyysalsabila/cloud-computing` (`koma-infra/`); `123450001` — Rekan Kelompok 1 (`https://github.com/rekan1/koma-infra.git`); `123450002` — Rekan Kelompok 2 (`https://github.com/rekan2/koma-infra.git`) |
| Tanggal | 2026-12-17 |

---

## 1. Ringkasan untuk direksi

Platform teknologi informasi Klinik Sehat Lampung (KSL) berawal dari insiden Senin pagi pukul 07.40 (**P5**), ketika log transaksi database penuh menghentikan sistem rekam medis elektronik (RME) selama **190 menit** dan baru diketahui setelah **23 klinik menelepon** (**O5**), sementara **41 akun dokter nonaktif** masih hidup dan tautan hasil lab sempat terbuka **11 hari** (**A6**). Setelah delapan babak pembangunan Infrastruktur sebagai Kode (IaC) dari Modul 01 sampai Modul 08 (`vanyysalsabila/cloud-computing`, tag `m01`–`m08`), seluruh cetak biru jaringan, komputasi, penyimpanan, keamanan rahasia, pemantauan SLO, tata kelola biaya per pusat biaya (`G1`), serta layanan kontainer *cloud-native* berskala otomatis dengan rilis *canary* kini didefinisikan secara deklaratif dan dapat dibangun ulang dari nol dalam waktu **2 menit 58,1 detik** (`docs/m08/catatan-bukti.md`), jauh melampaui target direksi **≤ 4 jam** (**P6**). Meskipun fondasi otomatis telah teruji dari pengembangan hingga pembersihan akun, **satu risiko terbuka yang masih tersisa** pada prototipe lab adalah belum dipisahkannya akun AWS produksi dari pengembangan maupun penandatanganan kriptografis image kontainer (*image signing*) beserta pencadangan lintas-region untuk data arsip S3 dan database RME inti (**S5**, **A2**, **G4**).

---

## 2. Arsitektur akhir

Arsitektur berikut memetakan komponen sistem **KSL** (**E1**, **C1**, **C6**, **H1–H5**) ke layanan AWS yang telah diimplementasikan pada stack OpenTofu `koma-infra/` dari `m01` hingga `m08`, beserta pemisahan tegas antara aset yang hidup di dalam kode per modul dan komponen yang berada di luar siklus bangun ulang stack layanan:

```text
+=======================================================================================+
| DI LUAR SIKLUS STACK LAYANAN HARIAN (Fondasi Akun & State Persisten - M00 & Registri) |
| - AWS Account <akun> (ap-southeast-2) + IAM OIDC Identity Provider (GitHub Actions)  |
| - m00-pagar    : S3 Account Public Access Block (4-opsi blokir publik global)         |
| - m00-state    : Bucket S3 State Remote (koma-123450022-tfstate-<akun>, KMS/AES256)   |
| - m00-pipeline : IAM Role OIDC GitHub Actions (koma-123450022-pipeline)               |
| - m00-verifier : IAM Role Read-Only audit verifier (koma-123450022-verifier-ro)       |
| - m08-registri : Amazon ECR IMMUTABLE + scan_on_push (koma-123450022-m08-api:8.x)     |
| - Data Historis: Bucket Arsip Medis S3 / Replikasi DB RME On-Premises (Metro, 40 dtk) |
+=======================================================================================+
                                           |
                       Tarikan image teraudit (OIDC m08-image)
                                           v
+=======================================================================================+
| DI DALAM KODE STACK KOMPUTASI & INTEGRASI (Dapat Dibangun Ulang < 3 Menit — M03..M08) |
|                                                                                       |
|  [140 Kios Klinik / Pasien / Portal Jadwal (C6)]                                      |
|            | HTTP :80 (terbatas CIDR sah, M05/M06/M08; TLS di produksi)               |
|            v                                                                          |
|  +---------------------------------------------------------------------------------+  |
|  | Application Load Balancer (koma-123450022-m08, Multi-AZ)                        |  |
|  |   |-- Bobot (100 - w)% --> TG Stabil (8.1.0)                                    |  |
|  |   '-- Bobot w% (mis. 5% KSL C4 / 20% lab) --> TG Canary                         |  |
|  +---------------------------------------------------------------------------------+  |
|            | Referenced SG :8080 (East-West terkunci, M03)                           |
|            v                                                                          |
|  +---------------------------------------------------------------------------------+  |
|  | Amazon ECS Cluster + Fargate Stateless API (C1: Pendaftaran & Jadwal, M08)      |  |
|  | - Task Role IAM minimal (hanya sns:Publish ke topik pesanan)                    |  |
|  | - Target Tracking Auto Scaling: ECSServiceAverageCPUUtilization = 50% (1-3)     |  |
|  | - Observability (M06/M08): CloudWatch Logs + Alarm p95 TargetResponseTime       |  |
|  +---------------------------------------------------------------------------------+  |
|            | POST /pesanan -> sns:Publish (H3 / C1)                                   |
|            v                                                                          |
|  [SNS Topic: pesanan] ---> [SQS Queue (vis 30s, maxReceiveCount=3) + DLQ (-gagal)]    |
|                                      | EventSourceMapping (ReportBatchItemFailures)   |
|                                      v                                                |
|                            [AWS Lambda Pengarsip (M07/M08)]                           |
|                                      | Idempoten: arsip/YYYY-MM-DD/<id>.json          |
|                                      v                                                |
|                            [S3 Bucket Arsip Terenkripsi & Privat (M04/M05/M07)]       |
|                                                                                       |
|  +---------------------------------------------------------------------------------+  |
|  | Tier Inti RME Terisolasi (Private Subnet Tanpa Rute Internet / NAT - M03/M04/M05) |  |
|  | - Database RME (S1, EBS terpisah) + Rahasia SSM SecureString berotasi KMS (M05) |  |
|  +---------------------------------------------------------------------------------+  |
+=======================================================================================+
```

Pemisahan ini memastikan **komputasi stateless (`m08-layanan`) dapat dibongkar setiap akhir pekan dan dibangun ulang seketika dari kode**, sementara identitas kepercayaan akun (`m00-*`), state remote (`m00-state`), serta image terverifikasi (`m08-registri`) bertahan melintasi siklus hidup infrastruktur.

---

## 3. Perjalanan per babak

Berikut ringkasan perjalanan delapan modul berdasarkan catatan bukti anggota `123450022` (dengan tinjauan silang bersama NIM `123450001` dan `123450002` sesuai jadwal `TIM.md`):

| Babak | Pertanyaan untuk kasus kelompok | Keputusan utama (`K-NN-*`) | Bukti (tag, berkas, run) |
|---|---|---|---|
| **M01** | Insiden apa yang memicu perubahan (`P5`)? | `K-01-001` s.d. `K-01-003`: Katalog ukuran `{kecil, sedang}`, refaktor `for_each` + `moved` tanpa replace agar RME 99,95% tak terhenti, blokir IP publik & wajib IMDSv2. | Tag `m01`, `docs/m01/catatan-bukti.md`, `koma-module-01.zip`, Potret 4 (`reproducible`, `45 dtk` apply ulang). |
| **M02** | *Bake* atau *fry*? | `K-02-001` s.d. `K-02-003`: Memanggang AMI mandiri (`32 dtk` boot vs `225 dtk` *fry*) dan *immutable server* untuk jaringan VPN 70 klinik (`E2`, `C3`). | Tag `m02`, `docs/m02/catatan-bukti.md`, AMI `ami-09f29c839d5eb91bc` → `ami-0dcf0d5ea0aaac2a9`. |
| **M03** | Jalur mana yang ditutup (`E3`, `A3`)? | `K-03-001` s.d. `K-03-003`: VPC 3 tier, DB tanpa IP publik/NAT ($0, `A1`), isolasi vendor 140 kios lewat ALB (`A4`), `65%` trafik east-west terkunci SG-to-SG. | Tag `m03`, `docs/m03/catatan-bukti.md`, VPC `vpc-031a89c32f91e1001`, cek `siklus_terpisah` lulus. |
| **M04** | Data mana yang harus selamat (`S1–S4`)? | `K-04-001` s.d. `K-04-003`: EBS data terpisah bertahan lintas replace DB, bucket hasil lab `versioning = Enabled` + lifecycle `90` hari, remote state S3. | Tag `m04`, `docs/m04/catatan-bukti.md`, volume `vol-041data99` selamat saat instance diganti (`RTO 38 dtk`). |
| **M05** | Temuan paling berbahaya (`A6`) dan pagarnya? | `K-05-001` s.d. `K-05-003`: Mengamankan 6 celah `m05-rawan` via KMS+SSM `SecureString`, `m00-pagar` blok publik global, state terenkripsi `aes_gcm`, pagar Trivy & Conftest. | Tag `m05`, `docs/m05/laporan-audit.md`, Trivy `0.76.2` & Conftest `0.71.1` (`6` gagal di `rawan`, `0` di `aman`). |
| **M06** | Bagaimana legacy dipindah dalam batas `L4`; SLO apa yang dijaga (`O1`)? | `K-06-001` s.d. `K-06-003`: Impor Sistem Antrean v0.9, *expand–contract* `biru → hijau` balik 1 ALB (jeda `0,0 dtk` < `2 dtk` `L4`), alarm CloudWatch `p95 > 0,3s`. | Tag `m06`, `docs/m06/catatan-bukti.md`, `koma probe` `0` gagal, deteksi alarm `3,37 mnt` vs `25 mnt` `O5`. |
| **M07** | Siapa membayar apa (`G1`, `G3`); apa yang hanya lewat pipeline (`H6`)? | `K-07-001` s.d. `K-07-004`: Satu modul `antrean-arsip` untuk `dev` (`CC-900`) & `prod` (`CC-210`, DLQ), OIDC GitHub Actions + Conftest memblokir perubahan manual konsol. | Tag `m07`, `docs/m07/catatan-bukti.md`, PR #1 (`49105146885` ditolak), PR #2 (`49106628089` → `dev` `49106745451`, `prod` `49107102238`). |
| **M08** | Cluster atau serverless (`C6`); berapa menit bangun ulang? | `K-08-001` s.d. `K-08-004`: ECS Fargate untuk API pendaftaran (`256 CPU/512 MiB`), Lambda pengarsip asinkron, canary `8.1.0` berbobot, bangun ulang penuh **2 menit 58,1 detik**. | Tag `m08`, `docs/m08/catatan-bukti.md`, `m08-image` Run `49113596394` (`8.0.0`) & `49115268303` (`8.1.0`), `bukti/bukti-m08.json` (`15/15 LULUS`). |

### Babak yang Paling Menentukan bagi KSL

1. **Segmentasi Jaringan & Isolasi Kios (`M03`)**: Memecah jaringan flat `/24` pusat data (**E7**) menjadi tier publik-aplikasi-database yang meniadakan akses internet maupun NAT dari subnet database (`K-03-003`). Server vendor pada 140 kios (**A4**) dipaksa melalui ALB HTTP alih-alih VPN langsung ke segmen database, menekan risiko ransomware dan eksfiltrasi data medis **6,8 TB** (**A1**, **S1**).
2. **Penegakan Rahasia & Shift-Left Policy (`M05`)**: Mengatasi insiden tautan hasil lab terbuka 11 hari (**A6**) melalui blokir publik tingkat akun (`aws_s3_account_public_access_block`), enkripsi SSE-KMS (`aws_kms_key`), injeksi kredensial *runtime* lewat `ExecStartPre` + IMDSv2 (`K-05-001`), serta gerbang **Conftest (`policy/m05.rego`)** yang menangkap Celah #1 (`Action = "*"`), #3 (`db_password` literal), dan #5 (`templatefile user_data`) yang luput dari pemindaian statis Trivy (`docs/m05/laporan-audit.md`).
3. **Migrasi Tanpa Henti & Deteksi Dini SLO (`M06`)**: Karena 140 kios memiliki alamat API tertanam di *firmware* yang butuh 3 bulan untuk diperbarui (**L2**), pola *Expand–Contract* mengimpor server v0.9 ke OpenTofu dan mengalihkannya ke `hijau` (`6.0.0`) di balik satu DNS ALB dengan **jeda terukur 0,0 detik** (`koma probe`, **L4**). Pemasangan alarm CloudWatch `p95 > 0,3 dtk` memangkas waktu deteksi gangguan dari **25 menit** (**O5**) menjadi **3,37 menit** (**15,6%** dari anggaran galat **21,6 menit/bulan** pada **O1**).
4. **Dekoupling Cloud-Native, Canary, & Bangun Ulang (`M08`)**: Memisahkan API pendaftaran *stateless* di ECS Fargate (`target tracking CPU 50%`, skala otomatis dari `1` ke `2` task pada `20:22:08 WIB`) dari pemrosesan pesanan/notifikasi asinkron SNS → SQS → Lambda + DLQ (`K-08-002`). Rilis versi `8.1.0` diuji lewat *weighted target group* (`20%` di lab, **5%** di produksi untuk 2 klinik percontohan **C4**) sebelum promosi dua langkah, dan terbukti mampu dibangun ulang utuh dari nol menjadi sehat dalam **2 menit 58,1 detik** (`tofu apply` `2m 35,43s` + `koma sehat` `22,6s`).

---

## 4. Keputusan arsitektur tersulit (ADR Ringkas — McCabe hlm. 23–24)

- **Judul ADR**: Pemilihan **ECS Fargate + Antrean Asinkron (SNS/SQS/Lambda)** dibanding **Amazon EKS (Kubernetes Terkelola)** atau **Serverless Publik Penuh** untuk Platform API & Notifikasi KSL.
- **Konteks**: KSL perlu memecah API pendaftaran/jadwal *stateless* dari inti RME (**C1**), menghadapi lonjakan Senin pagi **4,7×** (`90 → 420 req/detik`, **C2**, **C3**) serta semburan `30.000 pesan/jam` pukul 18.00 WIB, dengan kendala tim TI hanya **14 orang** (belum terbiasa IaC/Kubernetes, **E6**), kuota klaster terbagi **5 tim** (**C5**), serta larangan menempatkan API yang menyentuh rekam medis di serverless publik (**C6**).
- **Pilihan**: Menjalankan layanan API HTTP pada **ECS Fargate** (`koma-123450022-m08`, tanpa mengelola node EC2, terintegrasi langsung dengan ALB dan CloudWatch) sementara beban pengiriman/arsip pesan dialihkan secara asinkron ke modul **SNS → SQS → Lambda + DLQ**; hanya portal jadwal dokter berlabel *Publik* (**A1**) yang diizinkan memakai Cloud Run/serverless publik (**C6**).
- **Alternatif yang ditolak**:
  1. *Amazon EKS (Kubernetes terkelola)*: Memberikan kendali penuh (`ResourceQuota`, PDB, CRD Canary), namun biaya tetap control plane (~$72/bulan/klaster), manajemen upgrade versi K8s tiap beberapa bulan, serta kurva belajar tinggi terlalu membebani tim TI 14 orang (**E6**).
  2. *Serverless Publik Penuh (Lambda/Cloud Run) untuk semua endpoint*: Cepat menyala dan biaya Rp0 saat sepi, tetapi melanggar kepatuhan privasi KSL (**C6**, **A2**) bila dipakai mengakses RME, serta rentan *cold start* dan batas durasi bila langsung menghadapi koneksi pool database RME (14 kueri per rekam medis, **E3**).
- **Akibat (Konsekuensi)**: KSL memperoleh isolasi tugas per-*container* (*least privilege* task role `sns:Publish`), kesiapan ulang cepat (`2m 58,1s` dari nol pada Modul 08), serta ketahanan beban pukul 18.00 lewat *buffering* antrean SQS ber-DLQ; sebagai imbalan, tim menerima keterikatan pada konfigurasi ECS/IAM AWS dan wajib menambahkan *scheduled scaling* pra-puncak pagi agar tidak tertinggal oleh jeda 3 menit target tracking CPU.

---

## 5. Biaya dan pembersihan

1. **Realisasi Tagihan Akun Praktikum (`123450022`)**: Pengukuran melalui AWS Cost Explorer (`aws ce get-cost-and-usage`) pada akun `<akun>` di region `ap-southeast-2` menunjukkan biaya bersih (*UnblendedCost*) terhitung sekitar **`$0.00` USD** sepanjang **November 2026** (`-0.0000000036 USD`) maupun **1–18 Desember 2026** (`-0.0000000285 USD`, tercover AWS Free Tier / kredit akun edukasi karena seluruh stack latihan segera dibongkar seusai tiap sesi modul). Anggota `123450001` dan `123450002` menjalankan pola pembersihan identik di akun masing-masing.
2. **Resource Tersisa Setelah Pembersihan Modul 08**: Seluruh `33` resource komputasi dan jaringan aktif (`stacks/m08-layanan` — ECS cluster/service/tasks, ALB, Target Groups, Security Groups, SNS/SQS/Lambda/S3 arsip) telah dibersihkan tuntas (`Potret 7` pada `2026-12-17 23:56 WIB`: **`15/15 LULUS`**, `tugas_lulus: true`). Resource yang sengaja tersisa hanyalah fondasi akun (`m00-pagar`, `m00-state`, `m00-verifier`, `m00-pipeline`) serta repositori ECR `stacks/m08-registri` (`koma-123450022-m08-api`, berisi image `8.0.0` & `8.1.0`) yang akan dihancurkan via `tofu destroy` tepat setelah berkas tugas dikumpulkan agar tetap hemat $0.
3. **Estimasi Biaya Bulanan Penuh pada Skala Lab (`ap-southeast-2`, ~730 jam/bulan, tanpa Free Tier)**:
   - **ECS Fargate** (`0,25 vCPU / 0,5 GiB`, rata-rata 1 task 24/7 + sesekali skala 2 task saat puncak): ~**$10,50 – $12,00/bln**
   - **Application Load Balancer** (1 ALB + pemrosesan LCU trafik kecil): ~**$18,50 – $20,00/bln**
   - **Amazon ECR + S3 + SNS/SQS/Lambda + CloudWatch Logs** (1–5 image ~300 MB, pesan & arsip skala lab, retensi log 1–7 hari): ~**$0,50 – $1,50/bln**
   - **Total estimasi skala lab jika menyala 24/7 sebulan penuh**: sekitar **~$30 – $34 USD/bulan** (atau ~Rp 480–550 ribu/bulan — jauh di bawah plafon anggaran cloud publik KSL Rp 35 juta/bulan pada **G3**, namun akan membengkak jika ada NAT Gateway atau instance liar yang lupa dibongkar).

---

## 6. Batas desain dan pekerjaan berikutnya

Desain platform KSL hingga Modul 08 memiliki **empat keterbatasan jujur** yang perlu dituntaskan sebelum memasuki lingkungan produksi rumah sakit penuh:

1. **Lingkungan `dev` dan `prod` Masih Berbagi Satu Akun AWS & OIDC Role Pipeline Bersama**: Saat ini pemisahan `dev` vs `prod` hanya mengandalkan penamaan dan berkas state berbeda di satu akun `<akun>`, serta event `pull_request` dan `main` masih memakai role OIDC tulis yang sama (`K-07-004`). *Langkah perbaikan*: Gunakan arsitektur **AWS Organizations Multi-Account** (memisahkan akun `ksl-sandbox`, `ksl-staging`, `ksl-prod` dengan *Service Control Policy* blokir konsol manual **H6**), dan pisahkan role OIDC `read-only plan` pada `pull_request` dari role tulis khusus `environment: prod` berpersetujuan manual (*required reviewers*).
2. **Image Kontainer Belum Ditandatangani Kriptografis & Belum Memiliki Gerbang Kerentanan Blokir**: `m08-registri` sudah mengaktifkan `IMMUTABLE` dan `scan_on_push = true`, namun workflow `m08.yml` belum membubuhkan tanda tangan (*image signing* via Cosign/Notation + SBOM) dan belum memblokir deploy bila ditemukan CVE *CRITICAL*. *Langkah perbaikan*: Tambahkan pemindaian Trivy `CRITICAL/HIGH --exit-code 1` dan verifikasi tanda tangan Cosign sebelum task definition ECS maupun admission controller menarik image.
3. **Ketiadaan Backup Lintas-Region untuk Data Arsip S3 & Uji Pemulihan RME Terjadwal**: Pembangunan ulang dari nol pada Modul 08 membuktikan pemulihan **komputasi** (`2m 58,1s`), tetapi **tidak memulihkan data** arsip S3 maupun antrean yang terhapus saat bucket di-destroy (`K-08-004`, **S5**). *Langkah perbaikan*: Aktifkan **S3 Cross-Region Replication + Object Lock (WORM)** untuk hasil lab PDF (**S4**) serta skrip uji restore otomatis bulanan untuk replika RME di Metro (`S1`, `S5`) agar RTO ≤ 4 jam mencakup pemulihan data nyata, bukan sekadar kode layanan.
4. **Ketidaksinkronan Parameter Antrean/Kapasitas Skala Lab vs Beban Produksi KSL & Enkripsi TLS Ujung-ke-Ujung**: Listener ALB pada lab Modul 08 memakai HTTP `:80` terbatasi IP pengembang dan kapasitas Fargate `1–3` task (`0,25 vCPU`, ~10 req/dtk saat beban CPU berat), yang belum mampu menampung **420 req/dtk** (`O3`/`C3`) maupun memenuhi enkripsi in-transit penuh (**A2**). *Langkah perbaikan*: Pasang sertifikat ACM HTTPS `:443` dengan *redirect* paksa dari `:80`, sesuaikan ukuran task & *scheduled scaling* pra-07.00 dan pra-18.00 WIB, serta terapkan `ResourceQuota` nyata antar-5 tim (**C5**).
