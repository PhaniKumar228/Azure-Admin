# ==================================================================================
# Generate SQL Restore Scripts from .BAK Files
# Database name, logical names and physical file names are all read from the backup
# (RESTORE HEADERONLY / RESTORE FILELISTONLY) via SMO.
# ==================================================================================

param(
    [string]$ServerInstance = "(local)",
    [string]$BackupFolder   = "H:\Backups",
    [string]$DataFolder     = "D:\SQLData",
    [string]$LogFolder      = "L:\SQLLogs",
    [string]$OutputFile     = "C:\Temp\RestoreScripts.sql",
    [switch]$UseOriginalPaths   # keep the exact folder paths stored in the backup
)

# Load SQLPS
Import-Module SQLPS -DisableNameChecking

# SMO Server Object
$server = New-Object Microsoft.SqlServer.Management.Smo.Server $ServerInstance
$conn   = $server.ConnectionContext

$RestoreScripts = @()

Get-ChildItem $BackupFolder -Filter "*.bak" | Sort-Object Name | ForEach-Object {

    $BackupFile = $_.FullName
    $SafePath   = $BackupFile.Replace("'", "''")

    Write-Host "Processing $($_.Name)" -ForegroundColor Cyan

    try {

        # ---- Backup header: source database name ---------------------------------
        $header = $conn.ExecuteWithResults("RESTORE HEADERONLY FROM DISK = N'$SafePath'").Tables[0]

        # Use the latest FULL backup set in the file (BackupType 1 = Database)
        $set = $header.Rows |
            Where-Object { $_["BackupType"] -eq 1 } |
            Sort-Object { [int]$_["Position"] } |
            Select-Object -Last 1

        if (-not $set) {
            Write-Warning "No full database backup found in: $BackupFile"
            return
        }

        $DatabaseName = $set["DatabaseName"]      # source database name from the .bak
        $Position     = [int]$set["Position"]
        $BackupDate   = $set["BackupFinishDate"]

        # ---- File list: logical + physical names ---------------------------------
        $fileList = $conn.ExecuteWithResults(
            "RESTORE FILELISTONLY FROM DISK = N'$SafePath' WITH FILE = $Position"
        ).Tables[0]

        $MoveClauses = foreach ($file in $fileList.Rows) {

            $logicalName = $file["LogicalName"]
            $origPath    = $file["PhysicalName"]
            $fileType    = $file["Type"]          # D = data, L = log, S = filestream, F = fulltext

            if ($UseOriginalPaths) {
                $newPath = $origPath
            }
            else {
                # Same file name as in the backup, placed in the target folder
                $leaf   = Split-Path $origPath -Leaf
                $folder = if ($fileType -eq "L") { $LogFolder } else { $DataFolder }
                $newPath = Join-Path $folder $leaf
            }

            $ln = $logicalName.Replace("'", "''")
            $np = $newPath.Replace("'", "''")

            "    MOVE N'$ln' TO N'$np'"
        }

        $dbBracket = $DatabaseName.Replace("]", "]]")

        $Script = @"
-- Source DB: $DatabaseName | Backup finished: $BackupDate | File: $($_.Name)
RESTORE DATABASE [$dbBracket]
FROM DISK = N'$SafePath'
WITH FILE = $Position,
$($MoveClauses -join ",`r`n"),
    REPLACE,
    RECOVERY,
    STATS = 10;
GO

"@

        $RestoreScripts += $Script
    }
    catch {
        Write-Warning "Failed reading backup: $BackupFile"
        Write-Warning $_.Exception.Message
    }
}

$RestoreScripts | Out-File $OutputFile -Encoding UTF8

Write-Host ""
Write-Host "Restore script generated successfully." -ForegroundColor Green
Write-Host "Output file: $OutputFile" -ForegroundColor Yellow
