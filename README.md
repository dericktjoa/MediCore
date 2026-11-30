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
60%. Untuk demonstrasi scale-up, jalankan load generator ini pada terminal
terpisah, pantau HPA, lalu hapus generator agar beban berhenti:

```powershell
kubectl apply -f k8s/load-generator.yaml
kubectl get hpa --namespace medicore --watch
kubectl delete -f k8s/load-generator.yaml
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
