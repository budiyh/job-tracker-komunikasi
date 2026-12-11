param(
    [Parameter(Position = 0)]
    [ValidateSet("serve", "add", "search", "list", "prepare", "batch", "email", "send-mail")]
    [string]$Action = "serve",

    [string]$Company,
    [string]$Role = "Corporate Communication Specialist",
    [string]$Location = "Jakarta",
    [string]$Platform = "LinkedIn",
    [string]$Status = "Applied",
    [string]$ApplyUrl = "",
    [string]$HrEmail = "",
    [string]$CvFile = "",
    [string]$CsvPath = ".\targets.csv",
    [switch]$OpenUrls,
    [switch]$OpenDraft,
    [switch]$SendMail,
    [string]$Keyword = "Corporate Communication Public Relations Jakarta",
    [int]$Port = 8088
)

$dir        = Split-Path -Parent $MyInvocation.MyCommand.Path
$json       = Join-Path $dir "applications.json"
$configPath = Join-Path $dir "smtp_config.json"
$pySender   = Join-Path $dir "send_smtp.py"
$lettersDir = Join-Path $dir "output_letters"
$emailsDir  = Join-Path $dir "output_emails"

foreach ($folder in @($lettersDir, $emailsDir)) {
    if (-not (Test-Path $folder)) {
        New-Item -ItemType Directory -Path $folder -Force | Out-Null
    }
}

function Get-Apps {
    if (-not (Test-Path $json)) { return @() }
    $raw = Get-Content $json -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($raw)) { return @() }
    return @($raw | ConvertFrom-Json)
}

function Get-SmtpConfig {
    if (-not (Test-Path $configPath)) {
        throw "File smtp_config.json tidak ditemukan di $dir"
    }
    return (Get-Content $configPath -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function New-CoverLetter {
    param(
        [string]$TargetCompany,
        [string]$TargetRole,
        [string]$TargetLocation
    )
    $comp = if ([string]::IsNullOrWhiteSpace($TargetCompany)) { "[Nama Perusahaan]" } else { $TargetCompany.Trim() }
    $pos  = if ([string]::IsNullOrWhiteSpace($TargetRole)) { "Corporate Communication Specialist" } else { $TargetRole.Trim() }
    $loc  = if ([string]::IsNullOrWhiteSpace($TargetLocation)) { "Jakarta" } else { $TargetLocation.Trim() }

    return @"
Kepada Yth.
Tim Human Resources Development (HRD)
$comp
di $loc

Dengan hormat,

Saya yang bertanda tangan di bawah ini:
Nama                 : Budi Yuniharto, S.I.Kom., M.I.Kom.
Pendidikan Terakhir  : S2 Ilmu Komunikasi (Komunikasi Korporat) – Universitas Paramadina
Domisili             : Depok, Jawa Barat
Telepon / E-mail     : +62 851-5535-3836 | budi.idub88@gmail.com

Dengan ini mengajukan lamaran untuk posisi $pos di $comp.

Berbekal gelar S.I.Kom. (Jurnalistik) dan M.I.Kom. (Komunikasi Korporat) serta pengalaman lebih dari 10 tahun di bidang komunikasi internal/eksternal, media relations, dan manajemen redaksi, saya terbiasa mengelola komunikasi strategis, menyusun materi publikasi dan siaran pers, serta berkoordinasi dengan pemangku kepentingan maupun narasumber tingkat nasional.

Saat ini saya aktif sebagai Staf Komunikasi Internal & Eksternal di Masyarakat Telematika Indonesia (MASTEL) dan Redaktur Pelaksana di Bicaraberita.com, setelah sebelumnya berkarier sebagai redaktur dan reporter di Jagadtani.com, GenPI.co, dan Majalah Sindo Weekly (dengan capaian peningkatan trafik daring hingga 100% serta liputan ekonomi makro dan wawancara tokoh nasional).

Bersama email ini saya lampirkan CV terbaru saya untuk posisi tersebut. Saya berharap dapat berdiskusi lebih lanjut mengenai kontribusi yang dapat saya berikan bagi $comp.

Hormat saya,
Budi Yuniharto, S.I.Kom., M.I.Kom.
"@
}

function Send-ApplicationSmtp {
    param(
        [string]$TargetCompany,
        [string]$TargetRole,
        [string]$TargetLocation,
        [string]$RecipientEmail,
        [string]$AttachmentOverride
    )
    if ([string]::IsNullOrWhiteSpace($RecipientEmail)) {
        throw "Alamat Email HRD untuk $TargetCompany kosong."
    }

    $cfg = Get-SmtpConfig
    if ([string]::IsNullOrWhiteSpace($cfg.AppPassword) -or $cfg.AppPassword -like "ISI_16_DIGIT*") {
        throw "Isi terlebih dahulu AppPassword Gmail Anda di file smtp_config.json."
    }

    $cvName     = if ([string]::IsNullOrWhiteSpace($AttachmentOverride)) { $cfg.DefaultCvFile } else { $AttachmentOverride }
    $cvFullPath = if ([System.IO.Path]::IsPathRooted($cvName)) { $cvName } else { Join-Path $dir $cvName }
    $hasCv      = (-not [string]::IsNullOrWhiteSpace($cvName)) -and (Test-Path $cvFullPath)
    if (-not $hasCv) {
        Write-Warning "File lampiran CV tidak ditemukan di: $cvFullPath (mengirim tanpa lampiran)."
    }

    $subject = "Lamaran Kerja - $TargetRole - $($cfg.SenderName)"
    $body    = New-CoverLetter -TargetCompany $TargetCompany -TargetRole $TargetRole -TargetLocation $TargetLocation
    $pyCmd   = if (Get-Command python -ErrorAction SilentlyContinue) { "python" } elseif (Get-Command py -ErrorAction SilentlyContinue) { "py" } else { $null }

    if ($pyCmd -and (Test-Path $pySender)) {
        $payloadObj = [PSCustomObject]@{
            smtp_server  = [string]$cfg.SmtpServer
            smtp_port    = [int]$cfg.SmtpPort
            sender_name  = [string]$cfg.SenderName
            sender_email = [string]$cfg.SenderEmail
            app_password = ([string]$cfg.AppPassword) -replace '\s+', ''
            to_email     = $RecipientEmail.Trim()
            subject      = $subject
            body         = $body
            attach_path  = if ($hasCv) { $cvFullPath } else { "" }
        }
        $tmpPayload = Join-Path ([System.IO.Path]::GetTempPath()) "jobtracker_mail_$([Guid]::NewGuid().ToString('N')).json"
        try {
            ($payloadObj | ConvertTo-Json -Depth 4) | Set-Content -Path $tmpPayload -Encoding UTF8
            & $pyCmd $pySender $tmpPayload
            if ($LASTEXITCODE -ne 0) {
                throw "Pengiriman via send_smtp.py gagal (exit code $LASTEXITCODE)."
            }
            return
        } finally {
            Remove-Item -Path $tmpPayload -ErrorAction SilentlyContinue
        }
    }

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $mail = New-Object System.Net.Mail.MailMessage
    $mail.From            = New-Object System.Net.Mail.MailAddress($cfg.SenderEmail, $cfg.SenderName, [System.Text.Encoding]::UTF8)
    $mail.To.Add($RecipientEmail.Trim())
    $mail.Subject         = $subject
    $mail.SubjectEncoding = [System.Text.Encoding]::UTF8
    $mail.Body            = $body
    $mail.BodyEncoding    = [System.Text.Encoding]::UTF8
    $mail.IsBodyHtml      = $false

    $attachmentObj = $null
    if ($hasCv) {
        $attachmentObj = New-Object System.Net.Mail.Attachment($cvFullPath)
        $mail.Attachments.Add($attachmentObj)
    }

    $smtp = New-Object System.Net.Mail.SmtpClient($cfg.SmtpServer, [int]$cfg.SmtpPort)
    $smtp.EnableSsl = $true
    $smtp.UseDefaultCredentials = $false
    $smtp.Credentials = New-Object System.Net.NetworkCredential($cfg.SenderEmail, (([string]$cfg.AppPassword) -replace '\s+', ''))

    try {
        $smtp.Send($mail)
    } finally {
        if ($attachmentObj) { $attachmentObj.Dispose() }
        $mail.Dispose()
        $smtp.Dispose()
    }
}

function Save-AppEntry {
    param(
        [string]$TargetCompany,
        [string]$TargetRole,
        [string]$TargetLocation,
        [string]$TargetPlatform,
        [string]$TargetStatus,
        [string]$NotesText
    )
    $new = [PSCustomObject]@{
        id          = "ps-$([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds())-$(Get-Random -Maximum 999)"
        company     = $TargetCompany
        role        = $TargetRole
        location    = $TargetLocation
        platform    = $TargetPlatform
        status      = $TargetStatus
        dateApplied = (Get-Date -Format "yyyy-MM-dd")
        notes       = $NotesText
    }
    (@($new) + (Get-Apps)) | ConvertTo-Json -Depth 4 | Set-Content $json -Encoding UTF8
}

switch ($Action) {
    "add" {
        if (-not $Company) { Write-Warning "Gunakan -Company 'Nama Perusahaan'"; exit 1 }
        $safeName = ($Company -replace '[\\/:*?"<>|]', '_').Trim()
        $letterFile = Join-Path $lettersDir "Surat_Lamaran_${safeName}.txt"
        $letterBody = New-CoverLetter -TargetCompany $Company -TargetRole $Role -TargetLocation $Location
        $letterBody | Set-Content -Path $letterFile -Encoding UTF8
        $letterBody | Set-Clipboard
        Save-AppEntry -TargetCompany $Company -TargetRole $Role -TargetLocation $Location -TargetPlatform $Platform -TargetStatus $Status -NotesText "Surat dibuat: Surat_Lamaran_${safeName}.txt"
        Write-Host "Tersimpan & surat disalin ke clipboard: $letterFile" -ForegroundColor Green
    }

    "send-mail" {
        if (-not $Company -or -not $HrEmail) {
            Write-Warning "Gunakan: .\JobTracker.ps1 send-mail -Company 'Nama Perusahaan' -Role 'Posisi' -HrEmail 'hrd@perusahaan.co.id'"
            exit 1
        }
        try {
            Send-ApplicationSmtp -TargetCompany $Company -TargetRole $Role -TargetLocation $Location -RecipientEmail $HrEmail -AttachmentOverride $CvFile
            Save-AppEntry -TargetCompany $Company -TargetRole $Role -TargetLocation $Location -TargetPlatform "SMTP Email ($HrEmail)" -TargetStatus "Applied" -NotesText "Terkirim otomatis via SMTP ke $HrEmail"
            Write-Host "BERHASIL terkirim ke $HrEmail ($Company - $Role)." -ForegroundColor Green
        } catch {
            Write-Error "Gagal mengirim ke $HrEmail : $($_.Exception.Message)"
        }
    }

    "prepare" {
        if (-not $Company) { Write-Warning "Gunakan -Company 'Nama Perusahaan' -Role 'Posisi' [-ApplyUrl 'https://...']"; exit 1 }
        $safeName = ($Company -replace '[\\/:*?"<>|]', '_').Trim()
        $letterFile = Join-Path $lettersDir "Surat_Lamaran_${safeName}.txt"
        $letterBody = New-CoverLetter -TargetCompany $Company -TargetRole $Role -TargetLocation $Location
        $letterBody | Set-Content -Path $letterFile -Encoding UTF8
        $letterBody | Set-Clipboard
        Save-AppEntry -TargetCompany $Company -TargetRole $Role -TargetLocation $Location -TargetPlatform $Platform -TargetStatus $Status -NotesText "Paket siap kirim: $letterFile"
        if (-not [string]::IsNullOrWhiteSpace($ApplyUrl)) { Start-Process $ApplyUrl }
        Write-Host "Surat lamaran otomatis dibuat & disalin ke clipboard: $letterFile" -ForegroundColor Green
    }

    "batch" {
        $resolvedCsv = if ([System.IO.Path]::IsPathRooted($CsvPath)) { $CsvPath } else { Join-Path $dir $CsvPath }
        if (-not (Test-Path $resolvedCsv)) { Write-Warning "File CSV tidak ditemukan: $resolvedCsv"; exit 1 }

        $cfg      = if ($SendMail) { Get-SmtpConfig } else { $null }
        $delaySec = if ($cfg -and $cfg.DelaySeconds) { [int]$cfg.DelaySeconds } else { 5 }
        $rows     = Import-Csv -Path $resolvedCsv -Encoding UTF8
        $existing = Get-Apps
        $count    = 0

        foreach ($row in $rows) {
            $comp = $row.Company.Trim()
            if ([string]::IsNullOrWhiteSpace($comp)) { continue }

            $pos   = if ([string]::IsNullOrWhiteSpace($row.Role)) { "Corporate Communication Specialist" } else { $row.Role.Trim() }
            $loc   = if ([string]::IsNullOrWhiteSpace($row.Location)) { "Jakarta" } else { $row.Location.Trim() }
            $plat  = if ([string]::IsNullOrWhiteSpace($row.Platform)) { "LinkedIn" } else { $row.Platform.Trim() }
            $url   = if ($row.PSObject.Properties['ApplyUrl']) { $row.ApplyUrl.Trim() } else { "" }
            $email = if ($row.PSObject.Properties['HrEmail']) { $row.HrEmail.Trim() } else { "" }

            $safeName   = ($comp -replace '[\\/:*?"<>|]', '_').Trim()
            $letterFile = Join-Path $lettersDir "Surat_Lamaran_${safeName}.txt"
            $letterBody = New-CoverLetter -TargetCompany $comp -TargetRole $pos -TargetLocation $loc
            $letterBody | Set-Content -Path $letterFile -Encoding UTF8

            $alreadySent = $existing | Where-Object { $_.company -eq $comp -and $_.role -eq $pos -and $_.notes -like "*Terkirim otomatis via SMTP*" }

            if ($SendMail) {
                if ($alreadySent) {
                    Write-Host "[SKIP] $comp ($pos) sudah pernah terkirim via SMTP." -ForegroundColor Yellow
                    continue
                }
                if ([string]::IsNullOrWhiteSpace($email)) {
                    Write-Host "[SKIP] $comp tidak memiliki alamat HrEmail di CSV." -ForegroundColor Yellow
                    continue
                }
                try {
                    Send-ApplicationSmtp -TargetCompany $comp -TargetRole $pos -TargetLocation $loc -RecipientEmail $email -AttachmentOverride $CvFile
                    Save-AppEntry -TargetCompany $comp -TargetRole $pos -TargetLocation $loc -TargetPlatform "SMTP Email ($email)" -TargetStatus "Applied" -NotesText "Terkirim otomatis via SMTP ke $email"
                    $existing = Get-Apps
                    $count++
                    Write-Host "[$count] TERKIRIM ke $email ($comp - $pos)" -ForegroundColor Green
                    Start-Sleep -Seconds $delaySec
                } catch {
                    Write-Warning "Gagal kirim ke $comp ($email): $($_.Exception.Message)"
                }
            } else {
                $alreadyExists = $existing | Where-Object { $_.company -eq $comp -and $_.role -eq $pos }
                if (-not $alreadyExists) {
                    Save-AppEntry -TargetCompany $comp -TargetRole $pos -TargetLocation $loc -TargetPlatform $plat -TargetStatus $Status -NotesText "Batch: Surat dibuat"
                    $existing = Get-Apps
                }
                if ($OpenUrls -and -not [string]::IsNullOrWhiteSpace($url)) {
                    Start-Process $url
                    Start-Sleep -Milliseconds 600
                }
                $count++
                Write-Host "[$count] Disiapkan: $comp - $pos" -ForegroundColor Green
            }
        }
        Write-Host "Selesai memproses $count target." -ForegroundColor Cyan
    }

    "list" {
        Get-Apps | Select-Object dateApplied, company, role, platform, status | Format-Table -AutoSize
    }

    "search" {
        $q = [Uri]::EscapeDataString($Keyword)
        Start-Process "https://www.linkedin.com/jobs/search/?keywords=$q"
        Start-Process "https://id.jobstreet.com/id/jobs?keywords=$q"
        Start-Process "https://glints.com/id/opportunities/jobs/explore?keyword=$q"
    }

    "serve" {
        Start-Process "http://localhost:$Port/index.html"
        if (Get-Command python -ErrorAction SilentlyContinue) {
            python -m http.server $Port --directory $dir
        } elseif (Get-Command py -ErrorAction SilentlyContinue) {
            py -m http.server $Port --directory $dir
        } else {
            Start-Process (Join-Path $dir "index.html")
        }
    }
}

