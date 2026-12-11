SET NOCOUNT ON;

IF OBJECT_ID('tempdb..#UserCount') IS NOT NULL
    DROP TABLE #UserCount;

CREATE TABLE #UserCount
(
    ServerName     SYSNAME,
    DatabaseName   SYSNAME,
    TotalUsers     INT,
    CollectionTime DATETIME
);

DECLARE @DBName SYSNAME;
DECLARE @SQL NVARCHAR(MAX);

DECLARE db_cursor CURSOR FAST_FORWARD FOR
SELECT name
FROM sys.databases
WHERE state_desc = 'ONLINE'
      AND database_id > 4; -- Exclude system databases

OPEN db_cursor;
FETCH NEXT FROM db_cursor INTO @DBName;

WHILE @@FETCH_STATUS = 0
BEGIN
    SET @SQL = N'
    USE ' + QUOTENAME(@DBName) + N';

    INSERT INTO #UserCount
    (
        ServerName,
        DatabaseName,
        TotalUsers,
        CollectionTime
    )
    SELECT
        @@SERVERNAME,
        DB_NAME(),
        COUNT(*),
        GETDATE()
    FROM sys.database_principals
    WHERE principal_id > 4
      AND type IN (''S'',''U'',''G'',''E'',''X'')
      AND name NOT LIKE ''##%'';';

    EXEC (@SQL);

    FETCH NEXT FROM db_cursor INTO @DBName;
END

CLOSE db_cursor;
DEALLOCATE db_cursor;

SELECT *
FROM #UserCount
ORDER BY DatabaseName;
