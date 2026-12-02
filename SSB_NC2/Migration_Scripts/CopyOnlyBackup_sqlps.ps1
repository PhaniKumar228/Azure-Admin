<#
.SYNOPSIS
    SQL Server Copy-Only Full Backups using SQLPS

.DESCRIPTION
    - Reads databases from a text file
    - Collects database details before backup
    - Performs COPY_ONLY FULL backup with COMPRESSION and CHECKSUM
    - Verifies backup using RESTORE VERIFYONLY
    - Logs all activities to a log file
    - Backup naming convention:
      ServerName_DatabaseName_CopyOnly_YYYYMMDD_HHMMSS.bak

.EXAMPLE
    .\CopyOnlyBackup.ps1 `
        -ServerName SQLPROD01 `
        -DatabaseListFile C:\Scripts\DBList.txt `
        -BackupPath E:\SQLBackups
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$ServerName,

    [Parameter(Mandatory=$true)]
    [string]$DatabaseListFile,

    [Parameter(Mandatory=$true)]
    [string]$BackupPath
)

# Load SQLPS Module
Import-Module SQLPS -DisableNameChecking

# Create Backup Folder if Missing
if (!(Test-Path $BackupPath))
{
    New-Item -Path $BackupPath -ItemType Directory -Force | Out-Null
}

# Create Log File
$RunDate = Get-Date -Format "yyyyMMdd_HHmmss"
$LogFile = Join-Path $BackupPath "$($ServerName)_CopyOnlyBackup_$($RunDate).log"

function Write-Log
{
    param([string]$Message)

    $TimeStamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $Entry = "$TimeStamp : $Message"

    Write-Host $Entry
    Add-Content -Path $LogFile -Value $Entry
}

Write-Log "================================================================="
Write-Log "SQL Server Copy-Only Backup Started"
Write-Log "Server Name : $ServerName"
Write-Log "Database List : $DatabaseListFile"
Write-Log "Backup Path : $BackupPath"
Write-Log "================================================================="

# Read DB List
$Databases = Get-Content $DatabaseListFile | Where-Object {
    $_.Trim() -ne ""
}

foreach ($Database in $Databases)
{
    $Database = $Database.Trim()

    try
    {
        Write-Log ""
        Write-Log "Processing Database : $Database"

        #########################################################
        # Collect Database Information
        #########################################################

        $DBInfoQuery = @"
SELECT
    @@SERVERNAME AS ServerName,
    d.name AS DatabaseName,
    d.state_desc AS StateDesc,
    d.recovery_model_desc AS RecoveryModel,
    CAST(SUM(mf.size) * 8.0 / 1024 / 1024 AS DECIMAL(18,2)) AS SizeGB,
    d.compatibility_level AS CompatibilityLevel,
    d.create_date AS CreateDate
FROM sys.databases d
INNER JOIN sys.master_files mf
    ON d.database_id = mf.database_id
WHERE d.name = '$Database'
GROUP BY
    d.name,
    d.state_desc,
    d.recovery_model_desc,
    d.compatibility_level,
    d.create_date
"@

        $DBInfo = Invoke-Sqlcmd `
                    -ServerInstance $ServerName `
                    -Database master `
                    -Query $DBInfoQuery `
                    -ErrorAction Stop

        if ($DBInfo.Count -eq 0)
        {
            Write-Log "ERROR : Database $Database not found."
            continue
        }

        Write-Log "Database Information"
        Write-Log "-------------------------------"
        Write-Log "Database Name       : $($DBInfo.DatabaseName)"
        Write-Log "State               : $($DBInfo.StateDesc)"
        Write-Log "Recovery Model      : $($DBInfo.RecoveryModel)"
        Write-Log "Compatibility Level : $($DBInfo.CompatibilityLevel)"
        Write-Log "Database Size (GB)  : $($DBInfo.SizeGB)"
        Write-Log "Create Date         : $($DBInfo.CreateDate)"
        Write-Log "-------------------------------"

        #########################################################
        # Create Backup File Name
        #########################################################

        $BackupDate = Get-Date -Format "yyyyMMdd_HHmmss"

        $BackupFile = Join-Path `
            $BackupPath `
            "$($ServerName)_$($Database)_CopyOnly_$($BackupDate).bak"

        Write-Log "Backup File : $BackupFile"

        #########################################################
        # Backup Database
        #########################################################

        $BackupQuery = @"
BACKUP DATABASE [$Database]
TO DISK = N'$BackupFile'
WITH
    COPY_ONLY,
    COMPRESSION,
    CHECKSUM,
    INIT,
    STATS = 10;
"@

        $StartTime = Get-Date

        Write-Log "Backup Started"

        Invoke-Sqlcmd `
            -ServerInstance $ServerName `
            -Database master `
            -Query $BackupQuery `
            -QueryTimeout 0 `
            -ErrorAction Stop

        $EndTime = Get-Date

        Write-Log "Backup Completed Successfully"

        #########################################################
        # Verify Backup
        #########################################################

        Write-Log "Running RESTORE VERIFYONLY"

        $VerifyQuery = @"
RESTORE VERIFYONLY
FROM DISK = N'$BackupFile';
"@

        Invoke-Sqlcmd `
            -ServerInstance $ServerName `
            -Database master `
            -Query $VerifyQuery `
            -QueryTimeout 0 `
            -ErrorAction Stop

        Write-Log "RESTORE VERIFYONLY Completed Successfully"

        #########################################################
        # Backup File Statistics
        #########################################################

        if (Test-Path $BackupFile)
        {
            $BackupSizeGB = [math]::Round(
                ((Get-Item $BackupFile).Length / 1GB),2
            )

            $Duration = [math]::Round(
                (($EndTime - $StartTime).TotalMinutes),2
            )

            Write-Log "Backup Size (GB) : $BackupSizeGB"
            Write-Log "Duration (Min)   : $Duration"
        }

        Write-Log "STATUS : SUCCESS"
    }
    catch
    {
        Write-Log "STATUS : FAILED"
        Write-Log "ERROR  : $($_.Exception.Message)"
    }
}

Write-Log ""
Write-Log "================================================================="
Write-Log "Backup Job Completed"
Write-Log "Log File : $LogFile"
Write-Log "================================================================="
