<#
.SYNOPSIS
    SQL Server Copy-Only Full Database Backup Script

.DESCRIPTION
    - Reads database names from a text file
    - Takes COPY_ONLY FULL backups
    - Compression enabled
    - Backup format:
        ServerName_DatabaseName_CopyOnly_YYYYMMDD_HHMMSS.bak
    - Captures database details before backup
    - Logs database information and backup status to a log file

.REQUIREMENTS
    Install-Module SqlServer -Scope CurrentUser

.EXAMPLE
    .\CopyOnlyBackup.ps1 `
        -ServerName "SQLPROD01" `
        -DatabaseListFile "C:\Scripts\DBList.txt" `
        -BackupPath "E:\SQLBackups"
#>

param(
    [Parameter(Mandatory)]
    [string]$ServerName,

    [Parameter(Mandatory)]
    [string]$DatabaseListFile,

    [Parameter(Mandatory)]
    [string]$BackupPath
)

Import-Module SqlServer -ErrorAction Stop

# Create Log File
$TimeStamp = Get-Date -Format "yyyyMMdd_HHmmss"
$LogFile = Join-Path $BackupPath "BackupLog_$($ServerName)_$TimeStamp.log"

function Write-Log {
    param([string]$Message)

    $LogMessage = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') : $Message"
    Add-Content -Path $LogFile -Value $LogMessage
    Write-Host $LogMessage
}

Write-Log "============================================================"
Write-Log "Starting COPY_ONLY Backup Process"
Write-Log "SQL Server : $ServerName"
Write-Log "Database List File : $DatabaseListFile"
Write-Log "Backup Path : $BackupPath"
Write-Log "============================================================"

# Validate Inputs
if (!(Test-Path $DatabaseListFile)) {
    Write-Log "ERROR : Database list file not found."
    exit 1
}

if (!(Test-Path $BackupPath)) {
    New-Item -Path $BackupPath -ItemType Directory -Force | Out-Null
}

# Read Database List
$Databases = Get-Content $DatabaseListFile | Where-Object {
    $_ -and $_.Trim() -ne ""
}

foreach ($Database in $Databases) {

    $Database = $Database.Trim()

    try {

        Write-Log ""
        Write-Log "Processing Database : $Database"

        # Collect Database Information
        $DBInfoQuery = @"
SELECT
    SERVERPROPERTY('ServerName') AS ServerName,
    d.name AS DatabaseName,
    d.state_desc AS StateDesc,
    d.recovery_model_desc AS RecoveryModel,
    CAST(SUM(mf.size)*8.0/1024/1024 AS DECIMAL(18,2)) AS SizeGB
FROM sys.databases d
JOIN sys.master_files mf
    ON d.database_id = mf.database_id
WHERE d.name = '$Database'
GROUP BY
    d.name,
    d.state_desc,
    d.recovery_model_desc;
"@

        $DBInfo = Invoke-Sqlcmd `
                    -ServerInstance $ServerName `
                    -Database master `
                    -Query $DBInfoQuery `
                    -ErrorAction Stop

        if ($DBInfo) {

            Write-Log "Database Details:"
            Write-Log "Server Name     : $($DBInfo.ServerName)"
            Write-Log "Database Name   : $($DBInfo.DatabaseName)"
            Write-Log "State           : $($DBInfo.StateDesc)"
            Write-Log "Recovery Model  : $($DBInfo.RecoveryModel)"
            Write-Log "Size (GB)       : $($DBInfo.SizeGB)"
        }

        # Backup File Name
        $BackupTime = Get-Date -Format "yyyyMMdd_HHmmss"

        $BackupFile = Join-Path $BackupPath `
            "$($ServerName)_$($Database)_CopyOnly_$($BackupTime).bak"

        Write-Log "Backup File : $BackupFile"

        # Perform COPY_ONLY Full Backup
        Backup-SqlDatabase `
            -ServerInstance $ServerName `
            -Database $Database `
            -BackupFile $BackupFile `
            -CopyOnly `
            -CompressionOption On `
            -Initialize `
            -ErrorAction Stop

        Write-Log "SUCCESS : Backup completed successfully."

        # Capture Backup File Size
        if (Test-Path $BackupFile) {
            $FileSizeGB = [math]::Round((Get-Item $BackupFile).Length / 1GB,2)
            Write-Log "Backup Size (GB) : $FileSizeGB"
        }
    }
    catch {

        Write-Log "FAILED : Backup failed."
        Write-Log "ERROR  : $($_.Exception.Message)"
    }
}

Write-Log ""
Write-Log "============================================================"
Write-Log "Backup Process Completed"
Write-Log "Log File : $LogFile"
Write-Log "============================================================"
