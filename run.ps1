$f = "$([Environment]::GetFolderPath('Desktop'))\DiskHealthReport.ps1"
irm "https://raw.githubusercontent.com/sumit-dev-01/L2-powershell-scripts/master/DiskHealthReport.ps1" -OutFile $f
powershell -ExecutionPolicy Bypass -File $f
