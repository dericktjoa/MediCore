# MediCore

MediCore adalah aplikasi manajemen rumah sakit berbasis web untuk mengelola
pasien, dokter, appointment, jadwal dokter, dan resep obat. Aplikasi memiliki
tiga jenis pengguna: pasien, dokter, dan admin.

Frontend React dan backend Express berjalan dalam satu container aplikasi.
MongoDB tetap berjalan sebagai container terpisah.

## Prasyarat

- Docker Desktop atau Docker Engine yang sedang berjalan.
- PowerShell untuk contoh command di bawah.
- Port `5000` dan `27017` tersedia di komputer lokal.

Periksa instalasi Docker:

```powershell
docker version
docker compose version
```

## Menjalankan dengan Docker Compose

File `docker-compose.yml` mendefinisikan service, network, volume, port, dan
environment variable. Service aplikasi menggunakan image Docker Hub sesuai
`DOCKERHUB_USERNAME` dan `APP_VERSION`.

Salin template environment:

```powershell
Copy-Item .env.example .env
```

Isi `.env` dengan tag dan secret yang digunakan:

```text
DOCKERHUB_USERNAME=plankboard
APP_VERSION=1.0.0
MONGO_URI=mongodb://mongodb:27017/medicore
PORT=5000
JWT_SECRET=ganti-dengan-secret-lokal-yang-kuat
```

Pull image untuk seluruh service:

```powershell
docker compose pull
```

Jalankan seluruh service:

```powershell
docker compose up -d
```

Compose menjalankan `app`, `mongodb`, dan `os`. Periksa statusnya:

```powershell
docker compose ps
```

Buka aplikasi melalui:

```text
http://localhost:5000
```

Buat data awal:

```powershell
docker compose exec app npm run data
```

## Memperbarui App Saja

Untuk mengganti image `app` tanpa menghentikan service `mongodb` dan `os`,
ubah nilai `APP_VERSION` di `.env`, lalu jalankan perintah berikut:

```powershell
docker compose stop app
docker compose rm -f app
docker compose pull app
docker compose create app
docker compose start app
```

Nilai `APP_VERSION` pada `.env` menentukan versi image `app` yang digunakan
oleh Docker Compose. Periksa status service setelah pembaruan:

```powershell
docker compose ps
```

## Deployment Kubernetes

Folder [k8s](k8s) berisi manifest untuk MediCore, MongoDB, Prometheus, Grafana,
dan Horizontal Pod Autoscaler (HPA). Aplikasi dijalankan dengan dua replica
minimum dan dapat scale sampai lima replica berdasarkan penggunaan CPU.
MongoDB memakai StatefulSet dengan PersistentVolumeClaim.

Pastikan Docker Desktop Kubernetes aktif dan context-nya benar:

```powershell
kubectl config use-context docker-desktop
kubectl get nodes
```

Metrics Server diperlukan agar HPA dapat membaca penggunaan CPU. Instal dan
konfigurasikan untuk sertifikat kubelet Docker Desktop (langkah TLS ini hanya
untuk cluster development lokal):

```powershell
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/download/v0.9.1/components.yaml
kubectl patch deployment metrics-server --namespace kube-system --type=strategic --patch-file k8s/metrics-server-patch.yaml
kubectl rollout status deployment/metrics-server -n kube-system
kubectl top nodes
```

Buat namespace dan secrets secara lokal. Ganti password Grafana dengan nilai
yang kuat; jangan simpan secret ke Git:

```powershell
kubectl create namespace medicore --dry-run=client -o yaml | kubectl apply -f -
$jwtSecret = [guid]::NewGuid().ToString("N") + [guid]::NewGuid().ToString("N")
kubectl create secret generic medicore-secrets --namespace medicore --from-literal=JWT_SECRET="$jwtSecret" --dry-run=client -o yaml | kubectl apply -f -
$grafanaPassword = Read-Host "Grafana admin password"
kubectl create secret generic grafana-credentials --namespace medicore --from-literal=admin-user=admin --from-literal=admin-password="$grafanaPassword" --dry-run=client -o yaml | kubectl apply -f -
```

Jika password Grafana perlu dilihat lagi, baca dari Secret di komputer lokal:

```powershell
$encodedPassword = kubectl get secret grafana-credentials --namespace medicore -o jsonpath='{.data.admin-password}'
[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($encodedPassword))
```

Build image lokal dan terapkan semua manifest:

```powershell
docker build -t medicore:local .
kubectl apply -k k8s
kubectl rollout status statefulset/mongodb --namespace medicore
kubectl rollout status deployment/medicore-app --namespace medicore
kubectl get pods,services,hpa,pvc --namespace medicore
```

Akses aplikasi dari terminal PowerShell yang tetap berjalan:

```powershell
kubectl port-forward --namespace medicore service/medicore-app 5000:5000
```

Buka `http://localhost:30500`. Untuk membuat data awal, jalankan pada terminal
lain:

```powershell
$pod = kubectl get pods --namespace medicore -l app=medicore-app -o jsonpath='{.items[0].metadata.name}'
kubectl exec --namespace medicore $pod -- npm run data
```

### HPA dan Monitoring

Pastikan HPA menerima metrik:

```powershell
kubectl top pods --namespace medicore
kubectl get hpa --namespace medicore --watch
```

HPA menjaga minimum dua replica dan scale sampai lima saat CPU melewati target
60%. Untuk demonstrasi lonjakan pendaftaran pasien, jalankan script berikut
dari root repository pada terminal terpisah. Script mengirim request ke
NodePort lokal dan membersihkan akun uji setelah simulasi:

```powershell
.\scripts\simulate-patient-surge.ps1
```

Untuk memantau metrik aplikasi, buka port-forward berikut pada terminal
terpisah:

```powershell
kubectl port-forward --namespace medicore service/prometheus 9090:9090
kubectl port-forward --namespace medicore service/grafana 3000:3000
```

Prometheus tersedia di `http://localhost:9090` dan Grafana di
`http://localhost:3000`. Login Grafana menggunakan username `admin` dan password
yang dibuat di Secret. Datasource Prometheus dan dashboard **MediCore Overview**
sudah dikonfigurasi otomatis; contoh query: `http_requests_total` dan
`http_request_duration_seconds_count`.

Deployment aplikasi memiliki dua replica, rolling update, readiness/liveness
probes, dan PodDisruptionBudget. Docker Desktop tetap merupakan single-node
cluster; konfigurasi ini mendemonstrasikan replica pod dan failover pod, bukan
high availability terhadap kegagalan komputer/node. MongoDB juga memakai satu
replica dengan persistent storage, sehingga cluster ini cocok untuk UAS/demo
lokal dan bukan jaminan availability produksi 24/7.

## Push ke Main dan Membuat Tag

Setelah perubahan selesai dan sudah diuji, jalankan dari root repository:

```powershell
git switch main
git add .
git commit -m "Update documentation"
git tag v1.0.0
git push origin main
git push origin v1.0.0
```

Ganti `v1.0.0` dengan nomor versi yang sesuai. Pastikan branch aktif adalah
`main`. Tag dengan format `vMAJOR.MINOR.PATCH` digunakan untuk menandai versi
rilis.

## CI/CD

Workflow [ci-cd.yml](.github/workflows/ci-cd.yml) berjalan saat ada pull request
ke `main`, push ke `main` atau `v1.1.0`, atau push tag dengan format `v*.*.*`.

Tahapan CI/CD:

- Memvalidasi file workflow menggunakan `actionlint`.
- Menginstal dependency, menjalankan test frontend dan backend, serta build
  frontend.
- Memeriksa konfigurasi Docker Compose dan build Docker image.
- Saat terjadi push, login ke Docker Hub menggunakan GitHub Secrets, lalu build
  dan publish image MediCore dengan tag commit SHA dan tag versi.
- Deploy ke Docker Desktop Kubernetes melalui self-hosted GitHub Actions runner
  di komputer yang sama, lalu menunggu rolling update selesai.

Tambahkan repository Actions secrets `DOCKERHUB_USERNAME` dan
`DOCKERHUB_TOKEN`. Daftarkan self-hosted runner Windows melalui
`Settings > Actions > Runners`; jalankan runner sebagai user Windows yang sama
dengan Docker Desktop dan `kubectl` context `docker-desktop`. Sebelum pipeline
deploy pertama kali, buat `medicore-secrets` dan `grafana-credentials` seperti
langkah di atas pada cluster. GitHub-hosted runner tidak dapat mengakses cluster
Docker Desktop lokal, sehingga job deploy menggunakan self-hosted runner.

Image MediCore berisi backend Express, dependency backend, frontend React
production, dan Node.js runtime. MongoDB, data database, network, volume, dan
secret runtime tidak disimpan di dalam image.

## Kredensial Data Awal

Script [createAdmin.js](backend/createAdmin.js) membuat akun admin awal.
Password dokter dibuat oleh [createDoctors.js](backend/createDoctors.js).
Periksa isi kedua file tersebut untuk kredensial yang digunakan pada versi
image atau source code yang sedang dijalankan.

## Fitur Utama

### Pasien

- Melihat dashboard, appointment, resep, dokter, dan jadwal tersedia.
- Mencari dokter berdasarkan nama atau spesialisasi.
- Membuat, melihat, dan membatalkan appointment.
- Mengelola profile pasien.

### Dokter

- Melihat dan mengelola appointment serta jadwal praktik.
- Mengelola profile dokter.
- Melihat pasien.
- Membuat, mengubah, dan menghapus resep.

### Admin

- Melihat ringkasan kondisi rumah sakit.
- Mengelola akun dokter dan admin.
- Mengelola status pasien.

## Struktur Project

```text
.
├── backend/                  # REST API, model, route, dan seed data
├── frontend/                 # Source code dan build React
├── Dockerfile                # Multi-stage build frontend dan backend
├── docker-compose.yml        # Definisi service Docker
├── .env.example              # Template environment tanpa secret produksi
└── .github/workflows/        # Workflow CI dan publish image
```

## Port

| Port | Fungsi |
|---|---|
| `5000` | Frontend production dan REST API MediCore |
| `27017` | MongoDB |


# new

## Implementasi UAS: Perubahan dari v1.1.0

Bagian ini merangkum perubahan implementasi UAS yang ditambahkan setelah baseline
branch `v1.1.0` pada commit `570a310`. Implementasi Kubernetes, HPA, monitoring,
dan CI/CD berada di branch `main`, commit `194e976` (`Add Kubernetes UAS
deployment stack`). Tidak ada perubahan implementasi UAS yang ditambahkan ke
branch `v1.1.0`.

### Ringkasan kriteria UAS

| Kriteria | Implementasi |
|---|---|
| Kubernetes/Openshift | Deployment MediCore dan StatefulSet MongoDB di Kubernetes; diuji pada Docker Desktop Kubernetes. |
| Replikasi dan ketersediaan pod | MediCore mulai dengan 2 replica, rolling update tanpa menurunkan replica tersedia ke nol, readiness/liveness probe, dan PodDisruptionBudget. |
| Horizontal Pod Autoscaler | HPA berdasarkan CPU; minimum 2 dan maksimum 5 replica dengan target rata-rata 60% dari CPU request. |
| CI/CD | GitHub Actions menguji aplikasi, membangun dan menerbitkan image Docker Hub, lalu menerapkan manifest dan menunggu rollout Kubernetes melalui self-hosted runner. |
| Monitoring | Instrumentasi metrik aplikasi, Prometheus untuk scrape/penyimpanan, dan Grafana dengan dashboard MediCore. |

### Rincian perubahan kode

#### Backend dan metrik aplikasi

- [backend/server.js](./backend/server.js)
  - Menambahkan `GET /readyz`. Endpoint mengembalikan HTTP 200 jika koneksi
    Mongoose ke MongoDB siap, dan HTTP 503 jika belum siap. Kubernetes memakai
    endpoint ini sebagai readiness probe.
  - Menambahkan `GET /metrics` dalam format Prometheus.
  - Menambahkan counter `http_requests_total` dengan label method, route, dan
    status HTTP serta histogram `http_request_duration_seconds`.
  - Mengaktifkan metrik proses Node.js seperti resident memory.
  - Permintaan ke `/metrics` tidak dihitung sebagai request aplikasi agar
    scrape Prometheus tidak menggelembungkan counter request.
- [backend/package.json](./backend/package.json) dan
  [backend/package-lock.json](./backend/package-lock.json)
  - Menambahkan `prom-client` versi 15.1.3 untuk Node.js 20 yang digunakan
    Dockerfile.
- [backend/test/health.test.js](./backend/test/health.test.js)
  - Menguji health check, readiness 503 saat MongoDB belum tersambung, dan
    format metrik HTTP.

Endpoint `/healthz` tetap digunakan untuk liveness: proses aplikasi masih
hidup meskipun koneksi database belum siap. Ini membedakan restart container
dari pengalihan traffic ke pod yang belum siap.

#### Manifest Kubernetes

Seluruh manifest aplikasi berada di [k8s/](./k8s):

- [namespace.yaml](./k8s/namespace.yaml): membuat namespace `medicore`.
- [app.yaml](./k8s/app.yaml):
  - Membuat Deployment `medicore-app` dengan 2 replica awal.
  - Menetapkan resource request CPU `100m` dan memori `128Mi`, serta limit CPU
    `500m` dan memori `512Mi`; request CPU digunakan HPA sebagai dasar persentase.
  - Menambahkan startup, liveness, dan readiness probe.
  - Menggunakan rolling update `maxUnavailable: 0`, `maxSurge: 1`, preferensi
    anti-affinity pod, dan PodDisruptionBudget `minAvailable: 1`.
  - Mengekspos aplikasi melalui NodePort `30500`; alamat lokalnya
    `http://localhost:30500`.
  - Mengambil `JWT_SECRET` dari Kubernetes Secret `medicore-secrets`.
- [mongodb.yaml](./k8s/mongodb.yaml): membuat Service headless dan StatefulSet
  MongoDB dengan PersistentVolumeClaim `2Gi`.
- [hpa.yaml](./k8s/hpa.yaml): mengatur `autoscaling/v2`, target CPU 60%,
  minimum 2 dan maksimum 5 replica, scale-up cepat, dan stabilisasi scale-down
  selama 300 detik.
- [monitoring.yaml](./k8s/monitoring.yaml):
  - Menjalankan Prometheus dengan retensi data 7 hari dan penyimpanan persisten
    `2Gi`.
  - Membatasi izin Prometheus ke endpoint, pod, dan service dalam namespace
    `medicore`.
  - Menyediakan Grafana dengan penyimpanan `1Gi`, datasource Prometheus
    otomatis, dan dashboard `MediCore Overview`.
  - Dashboard menampilkan request per detik, jumlah endpoint pod aplikasi yang
    berhasil di-scrape, resident memory, dan penggunaan CPU proses Node.js.
- [kustomization.yaml](./k8s/kustomization.yaml): menggabungkan manifest utama
  agar dapat diterapkan dengan `kubectl apply -k k8s`.
- [metrics-server-patch.yaml](./k8s/metrics-server-patch.yaml): argumen
  kompatibilitas TLS kubelet untuk Metrics Server pada cluster Docker Desktop.
  Patch ini diterapkan terpisah karena Metrics Server berada di namespace
  sistem `kube-system`, bukan di manifest aplikasi.
- [scripts/simulate-patient-surge.ps1](./scripts/simulate-patient-surge.ps1):
  script PowerShell untuk mensimulasikan lonjakan pendaftaran pasien lewat
  NodePort. Script membuat akun uji dengan email unik lalu menghapusnya setelah
  simulasi; tidak perlu pod generator terpisah.

#### CI/CD

[.github/workflows/ci-cd.yml](./.github/workflows/ci-cd.yml) diperluas dengan:

1. Validasi workflow menggunakan actionlint.
2. Tes frontend dan backend, build frontend, validasi Docker Compose, dan build
   image.
3. Pada event push, menerbitkan image MediCore ke Docker Hub dengan tag commit
   SHA, tag branch bertanggal, atau tag versi semantik.
4. Menjalankan job deploy pada runner berlabel `self-hosted`, `windows`, dan
   `x64`; memilih context `docker-desktop`, menerapkan `k8s`, mengganti image
   Deployment ke tag commit SHA, lalu menunggu rollout selesai.

CI/CD otomatis memerlukan repository Actions secrets `DOCKERHUB_USERNAME` dan
`DOCKERHUB_TOKEN`, serta self-hosted runner Windows di komputer yang sama
dengan Docker Desktop. Runner harus berjalan sebagai user yang memiliki akses
ke context `docker-desktop`. Kedua Kubernetes Secret berikut juga harus dibuat
lebih dahulu di cluster:

- `medicore-secrets`, berisi `JWT_SECRET`.
- `grafana-credentials`, berisi `admin-user` dan `admin-password`.

Nilai secret tidak disimpan dalam repository atau image.

### Menjalankan deployment lokal

Prasyarat: Docker Desktop Kubernetes aktif, `kubectl` tersedia, dan context
yang dipilih adalah `docker-desktop`. Metrics Server dibutuhkan agar HPA dapat
membaca CPU. Untuk setup awal Docker Desktop, jalankan di PowerShell:

```powershell
kubectl config use-context docker-desktop
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/download/v0.9.1/components.yaml
kubectl patch deployment metrics-server --namespace kube-system --type=strategic --patch-file k8s/metrics-server-patch.yaml
kubectl rollout status deployment/metrics-server --namespace kube-system
kubectl top nodes
```

Opsi `--kubelet-insecure-tls` pada patch ditujukan untuk sertifikat kubelet di
cluster development lokal, bukan rekomendasi konfigurasi produksi. Siapkan
namespace dan secret sebelum membuat pod aplikasi:

```powershell
kubectl create namespace medicore --dry-run=client -o yaml | kubectl apply -f -
$jwtSecret = [guid]::NewGuid().ToString("N") + [guid]::NewGuid().ToString("N")
kubectl create secret generic medicore-secrets --namespace medicore --from-literal=JWT_SECRET="$jwtSecret" --dry-run=client -o yaml | kubectl apply -f -
$grafanaPassword = Read-Host "Grafana admin password"
kubectl create secret generic grafana-credentials --namespace medicore --from-literal=admin-user=admin --from-literal=admin-password="$grafanaPassword" --dry-run=client -o yaml | kubectl apply -f -
```

Build image lokal, terapkan manifest utama, lalu periksa workload:

```powershell
docker build -t medicore:local .
kubectl apply -k k8s
kubectl get pods,services,hpa,pvc --namespace medicore
kubectl rollout status deployment/medicore-app --namespace medicore
kubectl rollout status statefulset/mongodb --namespace medicore
```

Buka aplikasi di `http://localhost:30500`. Agar aplikasi tetap tersedia,
biarkan Docker Desktop dan Kubernetes aktif.

### Melihat dan menguji autoscaling

Buka satu terminal untuk memantau HPA dan satu terminal lain untuk metrik CPU:

```powershell
kubectl get hpa medicore-app --namespace medicore --watch
```

```powershell
kubectl top pods --namespace medicore -l app=medicore-app
kubectl describe hpa medicore-app --namespace medicore
```

Untuk memantau perubahan jumlah pod secara langsung, jalankan di terminal
terpisah:

```powershell
kubectl get hpa,deploy,pods --namespace medicore --watch
```

HPA menggunakan CPU, bukan `http_requests_total`, untuk menentukan jumlah pod.
Dengan request CPU aplikasi `100m`, target `60%` berarti pemakaian rata-rata
sekitar `60m` per pod menjadi ambang target. Jalankan script simulasi dari root
repository di terminal lain:

```powershell
.\scripts\simulate-patient-surge.ps1
```

Script mengirim pendaftaran pasien dummy dengan concurrency terbatas ke
`http://localhost:30500`. Akun uji diberi email unik dan dibersihkan otomatis
setelah script selesai. Jika cleanup otomatis gagal, gunakan perintah berikut
dengan ID akun uji yang dicetak script:

```powershell
kubectl exec --namespace medicore mongodb-0 -- mongosh medicore --quiet --eval 'db.users.deleteMany({ email: { $regex: "^hpa-demo-<run-id>-" } })'
```

Setelah beban dihentikan, HPA menunggu masa stabilisasi 300 detik sebelum
menurunkan jumlah replica. Periksa deployment untuk membandingkan jumlah pod
yang siap dengan nilai target HPA:

```powershell
kubectl get deployment medicore-app --namespace medicore
kubectl get hpa medicore-app --namespace medicore
```

### Melihat monitoring

Jalankan port-forward Grafana dan biarkan terminal tersebut terbuka:

```powershell
kubectl port-forward --namespace medicore service/grafana 3000:3000
```

Buka `http://localhost:3000/d/medicore-overview/medicore-overview`, login
dengan username `admin`, lalu pilih rentang waktu seperti **Last 1 hour**.
Jika password tidak tersedia, ambil dari secret lokal:

```powershell
$encodedPassword = kubectl get secret grafana-credentials --namespace medicore -o jsonpath='{.data.admin-password}'
[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($encodedPassword))
```

Grafana memakai Prometheus sebagai datasource. Untuk membuka UI Prometheus
secara langsung, jalankan port-forward pada terminal terpisah:

```powershell
kubectl port-forward --namespace medicore service/prometheus 9090:9090
```

Kemudian buka `http://localhost:9090/targets`; target `medicore-app` harus
berstatus **UP**. Contoh query PromQL:

```promql
sum(rate(http_requests_total[5m]))
sum(up{job="medicore-app"})
sum(process_resident_memory_bytes{job="medicore-app"}) / 1024 / 1024
sum by (instance) (rate(process_cpu_seconds_total{job="medicore-app"}[1m])) * 100
```

Grafik **Active app pods (scraped)** menghitung endpoint aplikasi yang berhasil
di-scrape Prometheus; nilainya menjadi perkiraan jumlah pod aplikasi aktif, bukan
replica yang diinginkan HPA.

Panel CPU Grafana menampilkan CPU yang digunakan proses Node.js per pod.
Persentasenya terhadap satu core, bukan persentase request CPU Kubernetes.
HPA tetap memakai CPU container dari Metrics Server; periksa nilai yang dipakai
HPA dengan `kubectl top pods --namespace medicore -l app=medicore-app`.

### Validasi yang dilakukan

Perintah verifikasi utama dari PowerShell di root repository:

```powershell
Push-Location backend
$env:JWT_SECRET = "ci-test-secret"
npm test
Pop-Location

Push-Location frontend
npm test -- --watchAll=false
npm run build
Pop-Location

docker build --tag medicore:local .
kubectl kustomize k8s
kubectl apply --dry-run=client -k k8s
git diff --check
```

- `backend`: 6 tes lulus dengan `JWT_SECRET` CI disediakan.
- `docker build --tag medicore:local .`: build berhasil.
- `kubectl kustomize k8s` dan `kubectl apply --dry-run=client -k k8s`: berhasil.
- Deployment lokal: endpoint `/readyz` membalas HTTP 200, pod aplikasi dan
  monitoring berjalan, Prometheus menampilkan target aplikasi **UP**, dan
  dashboard Grafana terprovisi.
- Uji beban: HPA membaca CPU di atas target dan aplikasi berhasil scale dari
  2 hingga 5 replica; load generator kemudian dihentikan.

Validasi actionlint belum dijalankan secara lokal karena binary tidak tersedia
di environment ini; workflow tetap memiliki job actionlint di CI.

### Batasan deployment Docker Desktop

Docker Desktop pada konfigurasi ini adalah cluster satu node. Aplikasi memiliki
replica pod, tetapi seluruh pod tetap berada pada satu node. MongoDB juga
memakai satu replica dengan storage persisten, bukan replica set. Karena itu
implementasi ini mendemonstrasikan Kubernetes, HPA, CI/CD, dan monitoring untuk
UAS, tetapi tidak memberi jaminan availability produksi 24/7 saat komputer
atau database gagal. Kebutuhan produksi memerlukan cluster multi-node dan
strategi high availability database.