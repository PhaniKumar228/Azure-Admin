# Ensure the SqlServer module is available
Import-Module SqlServer -ErrorAction SilentlyContinue

# Define your 5 target SQL Server instances
$Servers = @(
    "Server01",
    "Server02",
    "Server03\InstanceName",
    "Server04",
    "Server05"
)

# T-SQL query from the image
$Query = @"
DECLARE @Domain NVARCHAR(255);

EXEC master.dbo.xp_instance_regread
    N'HKEY_LOCAL_MACHINE',
    N'SYSTEM\CurrentControlSet\Services\Tcpip\Parameters',
    N'Domain',
    @Domain OUTPUT;

SELECT
    SERVERPROPERTY('ServerName') AS [SQLServerName],
    CAST(SERVERPROPERTY('MachineName') AS NVARCHAR(128))
        + COALESCE('.' + NULLIF(@Domain, ''), '') AS [FQDN],
    SERVERPROPERTY('ProductVersion') AS [Version],
    SERVERPROPERTY('Edition') AS [Edition],
    @@VERSION AS [VersionString],
    GETDATE() AS [CollectionTime];
"@

# Execute the query on each server and collect results
$Results = foreach ($Server in $Servers) {
    try {
        Invoke-Sqlcmd -ServerInstance $Server -Database "master" -Query $Query -TrustServerCertificate -ErrorAction Stop
    }
    catch {
        Write-Warning "Failed to query $Server : $($_.Exception.Message)"
    }
}

# Display results in a formatted table
$Results | Format-Table -AutoSize
