# Latihan 7.1 — Satu kode, dua lingkungan, satu pesan beracun

| Hal | Isi |
|---|---|
| Nama | Vany Salsabila Putri |
| NIM | 123450022 |
| Kelompok | `k01` |
| Kasus | Klinik Sehat Lampung (KSL) |

Berkas ini ditulis sendiri dan diunggah bersama `bukti/bukti-m07.json` (setelah Bagian G, potret terakhir kosong) ke **Latihan Mandiri di Lab — Modul 07**. Keluaran berasal dari akun dan terminal Anda sendiri; penjelasannya dengan kalimat Anda sendiri. Jangan menempelkan token verifier, isi state, atau 12 digit ID akun (tulis `<akun>`).

## 1. Dua plan, satu kode (B.2)

| Hal | dev | prod | Baris di `env/*.tfvars` penyebabnya |
|---|---|---|---|
| Resource yang dibuat (baris `Plan:`) | `Plan: 14 to add, 0 to change, 0 to destroy.` | `Plan: 15 to add, 0 to change, 0 to destroy.` | `dengan_dlq = false` (`dev.tfvars:6`) vs `dengan_dlq = true` (`prod.tfvars:6`) |
| Memori fungsi (MB) | `128` | `256` | `ukuran = "kecil"` (`dev.tfvars:4`) vs `ukuran = "sedang"` (`prod.tfvars:4`) |
| DLQ (`-gagal`) | Tidak dibuat (`count = 0`, `dlq_url = null`) | Dibuat (`koma-123450022-m07-prod-gagal`, retensi 4 hari) | `dengan_dlq = false` (`dev.tfvars:6`) vs `dengan_dlq = true` (`prod.tfvars:6`) |
| Retensi arsip (hari) | `1` hari | `7` hari | `retensi_hari = 1` (`dev.tfvars:5`) vs `retensi_hari = 7` (`prod.tfvars:5`) |
| `cost-center` | `CC-101` | `CC-210` | `cost_center = "CC-101"` (`dev.tfvars:2`) vs `cost_center = "CC-210"` (`prod.tfvars:2`) |
| `data-class` | `internal` | `rahasia` | `data_class = "internal"` (`dev.tfvars:3`) vs `data_class = "rahasia"` (`prod.tfvars:3`) |
| Anggaran (USD) | `2.0` USD/bulan | `5.0` USD/bulan | `anggaran_usd = 2` (`dev.tfvars:7`) vs `anggaran_usd = 5` (`prod.tfvars:7`) |

Mengapa modul tidak memerlukan satu pun `if lingkungan == "prod"`:
Karena seluruh perbedaan antar lingkungan diparameterisasi sebagai masukan eksplisit yang menggambarkan kapabilitas teknis (`ukuran`, `retensi_hari`, `dengan_dlq`, `cost_center`, `data_class`, `anggaran_usd`), bukan bercabang berdasarkan nama lingkungan. Modul `antrean-arsip` cukup memetakan `local.memori[var.ukuran]` dan `count = var.dengan_dlq ? 1 : 0`, sementara pemisahan state diurus oleh `env/<lingkungan>.backend.hcl`. Bila suatu saat KSL menambah lingkungan ketiga (`staging`, **G2**), cukup menambahkan berkas `staging.tfvars` dan `staging.backend.hcl` tanpa mengubah logika modul maupun kode utama.

## 2. Satu pesan beracun, dua nasib (D.1, D.2)

Potongan log prod (baris `gagal` dengan `messageId` yang sama):

```text
2026-12-02 13:44:49.342 WIB  {"gagal": "ff8b40e5-1b88-40d6-a7c3-a63ae6db53ac", "alasan": "field hilang: id_pesanan"}
2026-12-02 13:45:19.354 WIB  {"gagal": "ff8b40e5-1b88-40d6-a7c3-a63ae6db53ac", "alasan": "field hilang: id_pesanan"}
2026-12-02 13:45:49.356 WIB  {"gagal": "ff8b40e5-1b88-40d6-a7c3-a63ae6db53ac", "alasan": "field hilang: id_pesanan"}
```

Potongan log dev:

```text
2026-12-02 13:44:54.562 WIB  {"gagal": "25a4d8c9-3a0a-445b-960c-1f202e0610e7", "alasan": "field hilang: id_pesanan"}
2026-12-02 13:45:24.572 WIB  {"gagal": "25a4d8c9-3a0a-445b-960c-1f202e0610e7", "alasan": "field hilang: id_pesanan"}
2026-12-02 13:45:54.567 WIB  {"gagal": "25a4d8c9-3a0a-445b-960c-1f202e0610e7", "alasan": "field hilang: id_pesanan"}
2026-12-02 13:46:24.574 WIB  {"gagal": "25a4d8c9-3a0a-445b-960c-1f202e0610e7", "alasan": "field hilang: id_pesanan"}
... (terus berulang setiap 30 detik hingga lebih dari 10 kali)
```

| Hal | prod | dev |
|---|---|---|
| Jumlah percobaan yang terlihat | `3` kali | `>= 10` kali terus berulang |
| Jarak antarpercobaan (detik) | `30,01` dtk dan `30,00` dtk | `30,01` dtk, `30,00` dtk, `30,01` dtk |
| Tempat pesan berakhir | Dead-letter queue `koma-123450022-m07-prod-gagal` (`ApproximateNumberOfMessages = 1`) | Tetap bertahan di antrean utama `koma-123450022-m07-dev-antrean` sampai kedaluwarsa retensi `86400` dtk (1 hari) |

Penjelasan dengan *visibility timeout*, `maxReceiveCount`, dan `batchItemFailures`:
Saat Lambda menerima batch SQS berisi 5 pesanan sah dan 1 pesan rusak, fungsi `pengarsip.py` memproses setiap record satu per satu dan hanya mengembalikan `{"batchItemFailures": [{"itemIdentifier": "<messageId rusak>"}]}` karena `function_response_types = ["ReportBatchItemFailures"]` aktif pada event source mapping. Akibatnya SQS langsung menghapus 5 pesan sah, tetapi pesan rusak tidak dihapus: ia menjadi tersembunyi selama `visibility_timeout_seconds = 30` detik lalu muncul kembali untuk dicoba ulang. Pada lingkungan `prod`, antrean utama memiliki `redrive_policy` dengan `maxReceiveCount = 3` ke `koma-123450022-m07-prod-gagal`, sehingga setelah tepat 3 kali gagal SQS memindahkannya otomatis ke DLQ. Sebaliknya, `dev` memiliki `redrive_policy = null` sehingga pesan rusak tersebut terus berputar setiap 30 detik hingga `message_retention_seconds` (1 hari) habis.

Mengapa dua pesanan sah di batch yang sama hanya diarsipkan sekali, dan apa yang terjadi bila pesanan sah yang sama terkirim dua kali:
Karena fitur `ReportBatchItemFailures` memisahkan status per pesan di dalam batch, kelima pesanan sah tidak termasuk ke daftar `batchItemFailures` sehingga dianggap sukses dan dihapus dari antrean SQS setelah percobaan pertama — saat percobaan ulang ke-2 dan ke-3 hanya pesan rusak yang dikirim ulang ke Lambda. Sementara itu, bila pesanan sah yang sama terkirim dua kali (*at-least-once delivery*), `kunci_objek()` di `pengarsip.py` membentuk kunci S3 deterministik `arsip/<YYYY-MM-DD>/<id_pesanan>.json` sehingga `s3.put_object()` menulis menimpa kunci objek yang persis sama secara *idempotent* tanpa menciptakan berkas duplikat.

## 3. Showback (C.2)

Keluaran `koma showback`:

```text
Showback NIM 123450022, modul m07 (Resource Groups Tagging API; role IAM tidak terbaca)
lingkungan cost-center  data-class  resource
dev        CC-101       internal    1 lambda/event-source-mapping, 1 lambda/function, 1 logs/log-group, 1 s3, 1 sns, 1 sqs
prod       CC-210       rahasia     1 lambda/event-source-mapping, 1 lambda/function, 1 logs/log-group, 1 s3, 1 sns, 2 sqs
Tak bertuan (tanpa cost-center): 0
```

Keluaran `koma showback semua` (bagian "Tak bertuan"):

```text
Showback NIM 123450022, modul semua (Resource Groups Tagging API; role IAM tidak terbaca)
lingkungan cost-center  data-class  resource
dev        CC-101       internal    1 lambda/event-source-mapping, 1 lambda/function, 1 logs/log-group, 1 s3, 1 sns, 1 sqs
prod       CC-210       rahasia     1 lambda/event-source-mapping, 1 lambda/function, 1 logs/log-group, 1 s3, 1 sns, 2 sqs
Tak bertuan (tanpa cost-center): 3
  arn:aws:kms:ap-southeast-2:<akun>:key/3545d881-ed9f-4751-bff0-d4ef2d8e7e33 (modul m05)
  arn:aws:s3:::koma-123450022-tfstate-<akun> (modul -)
  arn:aws:kms:ap-southeast-2:<akun>:key/7decf9dc-1222-41e6-bae3-5dbde63cba01 (modul m05)
```

Apa saja yang tak bertuan, mengapa, dan pusat biaya G1 mana yang semestinya menanggungnya:
Resource tak bertuan terdiri dari 2 kunci KMS `modul m05` yang berstatus `PendingDeletion` (dibuat sebelum kewajiban label `cost-center` M07 diberlakukan, tidak ditagih biaya bulanan saat menunggu hapus) serta bucket S3 state bersama `koma-123450022-tfstate-<akun>` (`m00-state` yang menyimpan state seluruh modul sehingga tidak memakai tag `cost-center` proyek tunggal). Berdasarkan daftar pusat biaya **G1** kasus KSL, infrastruktur bersama seperti bucket `tfstate`, fondasi akun, dan pipeline CI/CD seharusnya dibebankan ke **`CC-900` (Platform TI bersama)**, sedangkan sumber daya keamanan khusus RME/rekam medis (seperti KMS untuk arsip data pasien) dibebankan ke **`CC-110` (Layanan Klinis RME)**.

## 4. Bukti

- Potret 2 (B.3) pada `13:44` WIB (`2026-12-02T06:44:07Z`), `Latihan lulus`: `True`
- Potret 3 (D.3) pada `14:23` WIB (`2026-12-02T07:23:16Z`), `dlq_menangkap`: `LULUS` (`DLQ prod memuat 1 pesan`)
- `latihan_lulus` dan `sumber` pada `bukti/bukti-m07.json` yang diunggah: `latihan_lulus: true`, `sumber: "lokal"`
