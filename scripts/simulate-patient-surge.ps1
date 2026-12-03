[CmdletBinding()]
param(
  [ValidateRange(10, 300)]
  [int]$DurationSeconds = 120,

  [ValidateRange(1, 10)]
  [int]$Concurrency = 10,

  [ValidateRange(1, 100)]
  [int]$MaxRequestsPerWorker = 60
)

$baseUrl = 'http://localhost:30500'
$runId = [guid]::NewGuid().ToString('N')
$emailPrefix = "hpa-demo-$runId-"
$deadlineUtc = [DateTime]::UtcNow.AddSeconds($DurationSeconds).ToString('o')
$jobs = @()
$results = @()
$requestFailures = 0
$firstFailure = $null
$cleanupFailed = $false

Write-Host "Mengirim beban pendaftaran pasien ke $baseUrl selama maksimal $DurationSeconds detik."
Write-Host "ID akun uji: $runId"
Write-Host "Concurrency: $Concurrency; batas akun uji: $($Concurrency * $MaxRequestsPerWorker)."

try {
  for ($worker = 1; $worker -le $Concurrency; $worker++) {
    $jobs += Start-Job -ArgumentList $baseUrl, $deadlineUtc, $emailPrefix, $worker, $MaxRequestsPerWorker -ScriptBlock {
      param($TargetUrl, $Deadline, $Prefix, $WorkerId, $RequestLimit)

      $stopAt = [DateTime]::Parse($Deadline).ToUniversalTime()
      $successCount = 0
      $failureCount = 0
      $workerFirstFailure = $null

      for ($requestNumber = 1; $requestNumber -le $RequestLimit -and [DateTime]::UtcNow -lt $stopAt; $requestNumber++) {
        $payload = @{
          firstName = 'Demo'
          lastName = 'Patient'
          email = "$Prefix$WorkerId-$requestNumber@example.test"
          password = 'DemoPatient123!'
          role = 'patient'
        } | ConvertTo-Json

        try {
          $null = Invoke-RestMethod `
            -Uri "$TargetUrl/api/signup" `
            -Method Post `
            -ContentType 'application/json' `
            -Body $payload `
            -TimeoutSec 15 `
            -ErrorAction Stop
          $successCount++
        } catch {
          $failureCount++
          if (-not $workerFirstFailure) {
            $workerFirstFailure = $_.Exception.Message
          }
        }

        Start-Sleep -Seconds 1
      }

      [pscustomobject]@{
        Successes = $successCount
        Failures = $failureCount
        FirstFailure = $workerFirstFailure
      }
    }
  }

  Wait-Job -Job $jobs | Out-Null
  $results = @(Receive-Job -Job $jobs)
  $requestFailures = ($results | Measure-Object -Property Failures -Sum).Sum
  if ($null -eq $requestFailures) {
    $requestFailures = 0
  }
  $successes = ($results | Measure-Object -Property Successes -Sum).Sum
  if ($null -eq $successes) {
    $successes = 0
  }
  $firstFailure = ($results | Where-Object { $_.FirstFailure } | Select-Object -First 1).FirstFailure

  Write-Host "Pendaftaran berhasil: $successes; gagal: $requestFailures."
} finally {
  $runningJobs = @($jobs | Where-Object { $_.State -eq 'Running' })
  if ($runningJobs.Count -gt 0) {
    Stop-Job -Job $runningJobs
  }
  if ($jobs.Count -gt 0) {
    Remove-Job -Job $jobs -Force
  }

  if ($jobs.Count -gt 0) {
    $cleanupQuery = 'db.users.deleteMany({ email: { $regex: "^' + $emailPrefix + '" } })'
    & kubectl exec --namespace medicore mongodb-0 -- mongosh medicore --quiet --eval $cleanupQuery
    if ($LASTEXITCODE -ne 0) {
      $cleanupFailed = $true
      Write-Error 'Akun pasien uji tidak dapat dibersihkan. Jalankan cleanup query dari README secara manual.'
    } else {
      Write-Host 'Akun pasien uji sudah dibersihkan dari MongoDB.'
    }
  }
}

if ($cleanupFailed) {
  throw 'Simulasi selesai, tetapi cleanup akun uji gagal.'
}
if ($requestFailures -gt 0) {
  throw "Sebagian request pendaftaran gagal. Kegagalan pertama: $firstFailure"
}
if ($successes -eq 0) {
  throw 'Tidak ada pendaftaran pasien uji yang berhasil; pastikan MediCore dan MongoDB siap.'
}
