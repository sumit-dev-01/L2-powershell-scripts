# Disk Health Report - works on Windows PowerShell 5.1 and later
param(
    [int]$SampleInterval = 2,   # seconds between samples
    [int]$MaxSamples     = 300  # 300 samples x 2 sec = about 10 minutes
)

# Restart as Administrator if needed
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin  = ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -SampleInterval $SampleInterval -MaxSamples $MaxSamples"
    exit
}

$sections = New-Object System.Collections.Generic.List[string]

# Show one table on screen and add it to the report
function Add-Section {
    param([string]$Title, [scriptblock]$Command)

    Write-Host "`n===== $Title =====" -ForegroundColor Cyan
    try {
        $data = @(& $Command)
        if ($data.Count -eq 0) {
            Write-Host "No data"
            $sections.Add("<h2>$Title</h2><p>No data</p>")
            return
        }
        $data | Format-Table -AutoSize -Wrap | Out-Host
        $table = ($data | ConvertTo-Html -Fragment) -join "`n"
        $sections.Add("<h2>$Title</h2>$table")
    }
    catch {
        $msg = $_.Exception.Message
        Write-Host "Not available: $msg" -ForegroundColor Yellow
        $sections.Add("<h2>$Title</h2><p>Not available: $([System.Net.WebUtility]::HtmlEncode($msg))</p>")
    }
}

Add-Section "1. Physical Disks" {
    Get-PhysicalDisk -ErrorAction Stop | Sort-Object { [int]$_.DeviceId } |
        Select-Object DeviceId, FriendlyName, SerialNumber, MediaType, HealthStatus,
            @{n='OperationalStatus'; e={ $_.OperationalStatus -join ', ' }},
            @{n='Size (GB)'; e={ [math]::Round($_.Size / 1GB, 1) }}
}

Add-Section "2. Reliability Counters (all details)" {
    $disks = Get-PhysicalDisk -ErrorAction Stop | Sort-Object { [int]$_.DeviceId }
    $results = foreach ($d in $disks) {
        [pscustomobject]@{ Id = $d.DeviceId; Data = ($d | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue) }
    }
    $names = $results.Data | Where-Object { $_ } | Select-Object -First 1 |
        ForEach-Object { $_.PSObject.Properties.Name } |
        Where-Object { $_ -notmatch '^(Cim|PS)|ObjectId|UniqueId|PassThrough' }

    foreach ($name in $names) {
        $row = [ordered]@{ Property = $name }
        foreach ($r in $results) {
            $value = $r.Data.$name
            if ($null -eq $value -or "$value" -eq '') { $value = 'N/A' }
            $row["Disk $($r.Id)"] = $value
        }
        [pscustomobject]$row
    }
}

Add-Section "3. SMART Failure Prediction" {
    Get-CimInstance -Namespace root/wmi -ClassName MSStorageDriver_FailurePredictStatus -ErrorAction Stop |
        Select-Object InstanceName, PredictFailure, Reason
}

Add-Section "4. Disk Status" {
    Get-Disk -ErrorAction Stop | Sort-Object Number |
        Select-Object Number, FriendlyName,
            @{n='OperationalStatus'; e={ $_.OperationalStatus -join ', ' }},
            HealthStatus, IsOffline, IsReadOnly
}

Add-Section "5. Temperature, Wear and Errors" {
    Get-PhysicalDisk -ErrorAction Stop | Sort-Object { [int]$_.DeviceId } |
        Get-StorageReliabilityCounter -ErrorAction Stop |
        Select-Object DeviceId, Temperature, TemperatureMax, Wear, ReadErrorsTotal, WriteErrorsTotal
}

$minutes = [math]::Round($SampleInterval * $MaxSamples / 60, 1)
Write-Host "`nChecking disk performance for about $minutes minutes. Please wait..." -ForegroundColor Green

Add-Section "6. Disk Performance ($minutes minutes)" {
    $paths = '\PhysicalDisk(*)\% Disk Time',
             '\PhysicalDisk(*)\Avg. Disk sec/Transfer',
             '\PhysicalDisk(*)\Disk Bytes/sec',
             '\PhysicalDisk(*)\Current Disk Queue Length'
    $count = 0
    $samples = Get-Counter -Counter $paths -SampleInterval $SampleInterval -MaxSamples $MaxSamples -ErrorAction SilentlyContinue |
        ForEach-Object {
            $count++
            Write-Progress -Activity "Checking disk performance" -Status "Sample $count of $MaxSamples" -PercentComplete ([math]::Min(100, $count * 100 / $MaxSamples))
            $_.CounterSamples
        }
    Write-Progress -Activity "Checking disk performance" -Completed

    $samples | Group-Object InstanceName, { ($_.Path -split '\\')[-1] } | Sort-Object Name | ForEach-Object {
        $stats = $_.Group | Measure-Object CookedValue -Average -Maximum
        [pscustomobject]@{
            Disk    = $_.Group[0].InstanceName
            Counter = ($_.Group[0].Path -split '\\')[-1]
            Average = [math]::Round($stats.Average, 4)
            Maximum = [math]::Round($stats.Maximum, 4)
        }
    }
}

# Save the report (plain, classic look)
$style = @"
<style>
body { font-family: 'Times New Roman', serif; color: #000; background: #fff; margin: 20px; }
h1 { text-align: center; margin-bottom: 4px; }
p.info { text-align: center; margin: 2px; }
h2 { font-size: 18px; margin-top: 24px; }
table { border-collapse: collapse; width: 100%; font-size: 13px; }
th, td { border: 1px solid #000; padding: 4px 6px; text-align: left; }
th { background: #ddd; }
</style>
"@

$header = @"
<h1>BootLab Diagnostics - Disk Health Report</h1>
<p class="info">bootlab_diagnostics@outlook.com | 7605898735</p>
<p class="info">Computer: $env:COMPUTERNAME | Date: $(Get-Date -Format 'dd-MM-yyyy HH:mm')</p>
"@

$fileName = "DiskReport_{0}_{1}.html" -f $env:COMPUTERNAME, (Get-Date -Format 'yyyyMMdd_HHmm')
$reportPath = Join-Path $PSScriptRoot $fileName
$html = "<!DOCTYPE html><html><head><meta charset='utf-8'><title>Disk Health Report</title>$style</head><body>$header$($sections -join "`n")</body></html>"

try {
    Set-Content -Path $reportPath -Value $html -Encoding UTF8 -ErrorAction Stop
    Write-Host "`nReport saved: $reportPath" -ForegroundColor Green
    Invoke-Item $reportPath
}
catch {
    Write-Host "Could not save report: $($_.Exception.Message)" -ForegroundColor Red
}

Read-Host "`nPress Enter to close"
