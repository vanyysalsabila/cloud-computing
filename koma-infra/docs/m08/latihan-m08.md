# Latihan 8.1 — Skala, canary, dan satu pesanan yang terbukti

| Hal | Isi |
|---|---|
| Nama | Vany Salsabila Putri |
| NIM | 123450022 |
| Kelompok | `k01` |
| Kasus | Klinik Sehat Lampung (KSL) |

Berkas ini ditulis sendiri dan diunggah bersama `bukti/bukti-m08.json` (setelah Bagian F, potret terakhir kosong) ke **Latihan Mandiri di Lab — Modul 08**. Keluaran berasal dari akun dan terminal Anda sendiri; penjelasannya dengan kalimat Anda sendiri. Jangan menempelkan token verifier atau 12 digit ID akun (tulis `<akun>`); nama DNS ALB boleh ditulis.

## 1. Skala yang terbukti (C.2)

Ringkasan `koma beban`:

```text
# Run 1 (beban utama, 4 pekerja paralel selama 240 detik ke /hitung?n=300000):
Permintaan 2545, gagal 2, p50 300 ms, p95 925 ms (total durasi 245.2 dtk; ~10.4 req/dtk)

# Run 2 (dorongan lanjutan agar melewati 3 datapoint berturut-turut, 6 pekerja selama 180 detik ke /hitung?n=500000):
Permintaan 1910, gagal 10, p50 480 ms, p95 873 ms
```

| Menit sejak beban mulai | `desiredCount` stabil | `runningCount` stabil | Catatan (aktivitas skala) |
|---|---|---|---|
| 0 | 1 | 1 | Beban dimulai pada 20:16 WIB ke ALB; CPU mulai naik pada 1 task `8.0.0` (256 CPU / 512 MiB) |
| 1–3 | 1 | 1 | CloudWatch TargetTracking `AlarmHigh` melampaui target 50%: `54.53%` (13:17 UTC / 20:17 WIB), `55.27%` (13:18 UTC), `59.13%` (13:19 UTC) |
| 5–6 | 2 | 1 | Aktivitas auto scaling `0014bb4e-f115-447c-972d-03998f9d50db` mengubah `desiredCount` dari `1` ke `2` pada `2026-12-13T20:22:08+07:00` |
| 7 | 2 | 2 | Pada `20:23:01 WIB`: `desired=2, running=2, pending=0`; 2 target terdaftar `healthy` di target group stabil ALB |

Mengapa jumlah task tidak naik seketika, dan mengapa tidak langsung turun setelah beban berhenti:
Pada konfigurasi `skala.tf`, kebijakan `TargetTrackingScaling` memantau `ECSServiceAverageCPUUtilization` terhadap target `50%` dengan periode 1 menit. AWS CloudWatch baru memicu `AlarmHigh` untuk menambah kapasitas setelah metrik melewati ambang selama **3 titik data (3 menit) berturut-turut** (`54.53%`, `55.27%`, `59.13%`) agar tidak bereaksi terhadap lonjakan sesaat. Setelah `Application Auto Scaling` menaikkan `desiredCount` pada `20:22:08 WIB`, ECS Fargate masih memerlukan waktu untuk menyewa ENI, menarik image dari ECR, menjalankan container, dan melewati 2 kali health check ALB (`/health` interval 15 detik, `healthy_threshold = 2`), sehingga task kedua baru berstatus `running` dan sehat sekitar 1 menit kemudian (`20:23:01 WIB`). Sebaliknya, setelah beban berhenti task tidak langsung turun karena AWS memberlakukan **15 titik data (15 menit) evaluasi metrik rendah** sebelum memicu `AlarmLow` guna mencegah osilasi (*thrashing*) antara tambah dan kurang task, ditambah `scale_in_cooldown = 120` detik (`scale_out_cooldown = 60` detik) di `skala.tf`.

Perbandingan dengan kebutuhan skala C3 dan batas C5 kasus saya:
Pada uji lab ini 1 task Fargate berukuran `kecil` (0,25 vCPU) hanya melayani ~`10,4 req/detik` pada beban komputasi `/hitung?n=300000` dengan `p95 = 925 ms` (melewati batas **E5** `p95 < 500 ms` ketika CPU jenuh) dan skala maksimumnya dipagari `skala_maks = 3` task. Pada kasus nyata Klinik Sehat Lampung (**C3**, **O3**), API pendaftaran menghadapi trafik normal `90 req/detik` hingga puncak Senin pagi `420 req/detik` (lonjakan **4,7 kali** pada **C2**) serta worker notifikasi harus memproses `30.000 pesan/jam` saat pengingat jadwal pukul 18.00 WIB — jauh melampaui kapasitas 1–3 task uji. Selain itu, karena **C5** membatasi kuota namespace ketika cluster dipakai bersama oleh **5 tim**, lonjakan skala mendadak saat musim MCU korporat (Februari–Maret, ±2.000 peserta/hari, **C2**) berisiko menghabiskan kuota tim lain kecuali KSL menetapkan `ResourceQuota`/`LimitRange` serta mengonfigurasi *scheduled scaling* sebelum pukul 07.00 dan 18.00 agar tidak terlambat menghadapi jeda alarm 3 menit.

## 2. Canary yang terukur (D.2)

Ringkasan `koma probe` dengan bobot canary 20:

| Sampel | Jawaban versi stabil (`8.0.0`) | Jawaban versi canary (`8.1.0`) | Persen canary |
|---|---|---|---|
| 475 total (468 sukses HTTP 200, 7 gagal `503` saat boot awal canary) | 408 | 60 | 12,82% dari 468 respons valid (~18,18% dari ~330 sampel valid setelah `8.1.0` siap pada detik 72,6) |

Mengapa persentase yang terukur tidak tepat 20, dan berapa sampel yang dibutuhkan agar selisihnya kecil:
Ada dua penyebab utama. Pertama, secara teknis dalam pengujian 240 detik (`.koma/probe-m08.json`), target group `canary` baru mulai melayani respons `8.1.0` pertama pada `alih_pada_detik = 72.6` detik (~144 sampel awal sepenuhnya jatuh ke `8.0.0`, dan antara detik 42,4–71,6 sempat terjadi 7 kegagalan `503` selama task baru berstatus siap). Jika hanya menghitung ~330 sampel valid sesudah detik ke-72,6, porsi canary adalah `60 / 330 = 18,18%` — selisih hanya `1,82%` dari `20%`. Kedua, secara statistik pemilihan *target group* berbobot pada ALB mengikuti **distribusi binomial** dengan $p = 0{,}20$. Untuk $n = 330$ sampel aktif pasca-siap, simpangan bakunya adalah $\sigma = \sqrt{p(1-p)/n} = \sqrt{0{,}2 \times 0{,}8 / 330} \approx 2{,}20\%$ ($\pm 7{,}3$ permintaan), sehingga `18,18%` berada tepat di dalam 1 simpangan baku ($1\sigma$). Untuk menekan selisih maksimum (margin of error 95%, $1{,}96\sigma$) agar berada di bawah $\pm 2\%$ pada $p = 0{,}20$, dibutuhkan sekitar $n \approx (1{,}96)^2 \times 0{,}20 \times 0{,}80 / (0{,}02)^2 \approx 1.537$ permintaan, atau sekitar $n \approx 6.147$ sampel jika ingin selisih $\le \pm 1\%$.

Metrik yang akan saya pakai untuk memutuskan promosi atau rollback (kaitkan dengan O1/E5 kasus saya):
Berdasarkan SLO Klinik Sehat Lampung (**O1**, **E4**, **E5**), promosi `canary` (`5%` trafik pada 2 klinik percontohan di luar jam sibuk pagi, **C4**) ke layanan stabil hanya disetujui setelah jendela pantau ≥ 15 menit memenuhi seluruh ambang berikut: (1) rasio HTTP `5xx` target group canary `≤ 0,05%` (**O1**) agar anggaran galat 30 hari (`21,6 menit`) tidak tergerus (**E4**); (2) latensi `p95 TargetResponseTime < 500 ms` (**E5**, dengan ambang peringatan internal `> 300 ms`); (3) tidak ada lonjakan error publikasi SNS pada `/pesanan` atau kegagalan kesehatan target ECS sehingga kesegaran pemrosesan hasil lab/notifikasi tetap `≤ 10 menit` (**O1**). Bila rasio galat > `0,05%` atau `p95 ≥ 500 ms` selama 1–2 menit berturut-turut, saya langsung melakukan *rollback* dengan menurunkan `bobot_canary = 0` pada ALB listener dan menonaktifkan service canary.

## 3. Satu pesanan dari API ke arsip (B.6)

Keluaran `koma pesan` (satu baris):

```text
202  P-4492654fa023  8.0.0
```

Kunci objek di bucket arsip dan baris log fungsi pengarsip untuk pesanan itu:

```text
# Bucket S3: s3://koma-123450022-m08-prod-arsip-<akun>/arsip/2026-12-13/P-4492654fa023.json (ukuran: 155 byte)
# Log Group: /aws/lambda/koma-123450022-m08-prod-pengarsip
2026-12-13T13:15:24.019000+00:00 ... {"arsip": "arsip/2026-12-13/P-4492654fa023.json"}
REPORT ... Duration: 1392.36 ms   Init Duration: 268.98 ms   Max Memory Used: 92 MB / 256 MB
```

Jalur pesanan dan identitas yang mengizinkan setiap langkahnya:
1. Klien dari IP resmi (`var.cidr_saya`) mengirim `POST /pesanan` ke ALB (`koma-123450022-m08`), diizinkan oleh aturan *ingress* port 80 pada `aws_security_group.alb`, lalu diteruskan melalui *referenced security group* port 8080 ke `aws_security_group.task`.
2. Container API `koma_layanan.py` di ECS Fargate berjalan memakai **Task Role IAM** `koma-123450022-m08-api` (bukan execution role, dan tanpa secret statis di env) yang mengizinkan aksi `sns:Publish` khusus pada ARN topik `koma-123450022-m08-prod-pesanan` ke endpoint SNS melalui rule egress TCP 443.
3. Topik SNS meneruskan pesan JSON pesanan ke antrean SQS `koma-123450022-m08-prod-antrean`, diizinkan oleh **`aws_sqs_queue_policy.dari_topik`** (`Principal: sns.amazonaws.com`, `Action: sqs:SendMessage`, bersyarat `aws:SourceArn` topik tersebut); pesan bermasalah setelah 3 kali gagal dialihkan ke DLQ `-gagal`.
4. Event Source Mapping memicu fungsi Lambda `koma-123450022-m08-prod-pengarsip` menggunakan **Lambda Execution Role** `koma-123450022-m08-prod-pengarsip` yang mengizinkan baca/hapus SQS (`sqs:ReceiveMessage`, `sqs:DeleteMessage`, `sqs:GetQueueAttributes`), tulis log CloudWatch (`logs:CreateLogStream`, `logs:PutLogEvents`), dan unggah objek idempoten ke bucket `koma-123450022-m08-prod-arsip-<akun>` lewat izin `s3:PutObject` pada prefix `arsip/*`.

## 4. Bukti

- Potret 2 (C.2) pada `2026-12-13 20:23:57 WIB` (`2026-12-13T13:23:57Z`), `skala_keluar`: **LULUS** (`layanan stabil pernah berskala ke 2 task atau lebih`, `diinginkan: 2, berjalan: 2`)
- Potret 3 (D.2) pada `2026-12-13 20:33:12 WIB` (`2026-12-13T13:33:12Z`), `canary_berbobot`: **LULUS** (`canary 8.1.0 pernah menerima sebagian permintaan`, `stabil 8.0.0 bobot 80`, `canary 8.1.0 bobot 20`)
- `latihan_lulus` dan `sumber` pada `bukti/bukti-m08.json` yang diunggah: `latihan_lulus: true`, `sumber: "lokal"` (skor latihan `1.0`, terverifikasi penuh sampai Potret 7 `2026-12-17 23:56:00 WIB` dengan `tugas_lulus: true`)
