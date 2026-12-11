$ErrorActionPreference = "Continue"
$WorkDir = "C:\Users\Budi Yuniharto\Documents\job-tracker-komunikasi"
Set-Location -Path $WorkDir

$LogFile = Join-Path $WorkDir "pipeline.log"
$Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
Add-Content -Path $LogFile -Value "=== [$Timestamp] Memulai AutoJobPipeline ==="

cmd /c "python `"$WorkDir\fetch_jobs.py`" 2>&1" | Out-File -FilePath $LogFile -Append -Encoding UTF8
& "$WorkDir\JobTracker.ps1" batch -CsvPath "$WorkDir\targets.csv" -SendMail 2>&1 | Out-File -FilePath $LogFile -Append -Encoding UTF8

$GitStatus = git status --porcelain applications.json targets.csv
if (-not [string]::IsNullOrWhiteSpace($GitStatus)) {
    cmd /c "git add applications.json targets.csv 2>&1" | Out-File -FilePath $LogFile -Append -Encoding UTF8
    $CommitMsg = "Auto-update job applications ($(Get-Date -Format 'yyyy-MM-dd HH:mm'))"
    cmd /c "git commit -m `"$CommitMsg`" 2>&1" | Out-File -FilePath $LogFile -Append -Encoding UTF8
    cmd /c "git push 2>&1" | Out-File -FilePath $LogFile -Append -Encoding UTF8
    Add-Content -Path $LogFile -Value "[$Timestamp] Perubahan berhasil di-push ke GitHub Pages."
} else {
    Add-Content -Path $LogFile -Value "[$Timestamp] Tidak ada perubahan data baru untuk di-push."
}
