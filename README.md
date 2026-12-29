# Disk Health Report

Checks the health of the disks in a Windows PC.

## Run

Open PowerShell and paste:

```powershell
irm https://raw.githubusercontent.com/sumit-dev-01/L2-powershell-scripts/master/run.ps1 | iex
```

## What it does

- Downloads the script to the Desktop and runs it
- Asks for Admin permission if needed
- Shows disk health, SMART status, temperature, wear and errors
- Checks disk performance for about 10 minutes
- Saves an HTML report on the Desktop and opens it

It only reads disk information. It does not repair or delete anything on the disk.
