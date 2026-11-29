:ON ERROR EXIT
-- SQLCMD Mode requerido. Ejecutar entero en instancia de laboratorio.
-- Usa exclusivamente EC3_PITR_Origen y EC3_PITR_Recuperada. No usar esos nombres para otras bases.
USE master;
GO
IF DB_ID(N'EC3_PITR_Origen') IS NOT NULL OR DB_ID(N'EC3_PITR_Recuperada') IS NOT NULL
    THROW 51300,N'Ya existe una base de esta demostración. Use otra instancia limpia o revise las copias previas.',1;
CREATE DATABASE EC3_PITR_Origen;
GO
ALTER DATABASE EC3_PITR_Origen SET RECOVERY FULL;
GO
CREATE TABLE EC3_PITR_Origen.dbo.Marcador (
    Codigo int NOT NULL PRIMARY KEY, Descripcion nvarchar(80) NOT NULL,
    Registrado datetime2(3) NOT NULL DEFAULT SYSDATETIME()
);
DECLARE @Backup nvarchar(260)=CONVERT(nvarchar(260),SERVERPROPERTY('InstanceDefaultBackupPath'));
DECLARE @Data nvarchar(260)=CONVERT(nvarchar(260),SERVERPROPERTY('InstanceDefaultDataPath'));
DECLARE @Log nvarchar(260)=CONVERT(nvarchar(260),SERVERPROPERTY('InstanceDefaultLogPath'));
IF @Backup IS NULL OR @Data IS NULL OR @Log IS NULL
    THROW 51301,N'Revise las rutas de la instancia.',1;
IF RIGHT(@Backup,1) NOT IN (NCHAR(92),N'/')
    SET @Backup+=CASE WHEN @Backup LIKE N'%/%' THEN N'/' ELSE NCHAR(92) END;
IF RIGHT(@Data,1) NOT IN (NCHAR(92),N'/')
    SET @Data+=CASE WHEN @Data LIKE N'%/%' THEN N'/' ELSE NCHAR(92) END;
IF RIGHT(@Log,1) NOT IN (NCHAR(92),N'/')
    SET @Log+=CASE WHEN @Log LIKE N'%/%' THEN N'/' ELSE NCHAR(92) END;
DECLARE @Tag nvarchar(36)=CONVERT(nvarchar(36),NEWID());
DECLARE @Full nvarchar(4000)=@Backup+N'EC3_'+@Tag+N'_Full.bak',
        @Dif nvarchar(4000)=@Backup+N'EC3_'+@Tag+N'_Dif.bak',
        @L1 nvarchar(4000)=@Backup+N'EC3_'+@Tag+N'_Log1.trn',
        @L2 nvarchar(4000)=@Backup+N'EC3_'+@Tag+N'_Log2.trn';
INSERT EC3_PITR_Origen.dbo.Marcador(Codigo,Descripcion) VALUES (1,N'Antes del Full');
BACKUP DATABASE EC3_PITR_Origen TO DISK=@Full WITH INIT,CHECKSUM,STATS=10;
INSERT EC3_PITR_Origen.dbo.Marcador(Codigo,Descripcion) VALUES (2,N'Antes del diferencial');
BACKUP DATABASE EC3_PITR_Origen TO DISK=@Dif WITH DIFFERENTIAL,INIT,CHECKSUM,STATS=10;
INSERT EC3_PITR_Origen.dbo.Marcador(Codigo,Descripcion) VALUES (3,N'Registro válido del log 1');
BACKUP LOG EC3_PITR_Origen TO DISK=@L1 WITH INIT,CHECKSUM,STATS=10;
INSERT EC3_PITR_Origen.dbo.Marcador(Codigo,Descripcion) VALUES (4,N'Registro válido del log 2');
WAITFOR DELAY '00:00:02';
DECLARE @Corte datetime=GETDATE();
WAITFOR DELAY '00:00:02';
DELETE EC3_PITR_Origen.dbo.Marcador WHERE Codigo=4; -- incidente simulado.
BACKUP LOG EC3_PITR_Origen TO DISK=@L2 WITH INIT,CHECKSUM,STATS=10;
RESTORE VERIFYONLY FROM DISK=@Full WITH CHECKSUM;
RESTORE VERIFYONLY FROM DISK=@Dif WITH CHECKSUM;
RESTORE VERIFYONLY FROM DISK=@L1 WITH CHECKSUM;
RESTORE VERIFYONLY FROM DISK=@L2 WITH CHECKSUM;
SELECT @Full AS Full_bak,@Dif AS Diferencial_bak,@L1 AS Log1_trn,@L2 AS Log2_trn,@Corte AS StopAtHoraServidor;
SELECT b.type,b.first_lsn,b.last_lsn,b.database_backup_lsn,b.differential_base_lsn,m.physical_device_name
FROM msdb.dbo.backupset b JOIN msdb.dbo.backupmediafamily m ON b.media_set_id=m.media_set_id
WHERE b.database_name=N'EC3_PITR_Origen' AND m.physical_device_name IN (@Full,@Dif,@L1,@L2)
ORDER BY b.backup_set_id;
DECLARE @Inicio datetime2=SYSDATETIME(), @LogicalData sysname,@LogicalLog sysname;
SELECT @LogicalData=name FROM EC3_PITR_Origen.sys.database_files WHERE type=0;
SELECT @LogicalLog=name FROM EC3_PITR_Origen.sys.database_files WHERE type=1;
IF DB_ID(N'EC3_PITR_Recuperada') IS NOT NULL
    THROW 51302,N'El destino ya existe. Restauración cancelada.',1;
DECLARE @Restore nvarchar(max)=N'RESTORE DATABASE EC3_PITR_Recuperada FROM DISK=@Full
WITH REPLACE, NORECOVERY, CHECKSUM, STATS=10, MOVE '+QUOTENAME(@LogicalData,CHAR(39))
    +N' TO N'''+REPLACE(@Data+N'EC3_PITR_'+@Tag+N'.mdf',N'''',N'''''')+N''', MOVE '
    +QUOTENAME(@LogicalLog,CHAR(39))+N' TO N'''
    +REPLACE(@Log+N'EC3_PITR_'+@Tag+N'_log.ldf',N'''',N'''''')+N''';';
EXEC sys.sp_executesql @Restore,N'@Full nvarchar(4000)',@Full=@Full;
RESTORE DATABASE EC3_PITR_Recuperada FROM DISK=@Dif WITH NORECOVERY,CHECKSUM;
RESTORE LOG EC3_PITR_Recuperada FROM DISK=@L1 WITH NORECOVERY,STOPAT=@Corte,CHECKSUM;
RESTORE LOG EC3_PITR_Recuperada FROM DISK=@L2 WITH NORECOVERY,STOPAT=@Corte,CHECKSUM;
RESTORE DATABASE EC3_PITR_Recuperada WITH RECOVERY;
ALTER DATABASE EC3_PITR_Recuperada SET MULTI_USER;
DECLARE @RtoMs bigint=DATEDIFF_BIG(millisecond,@Inicio,SYSDATETIME());
-- SQL dinámico evita resolver una base que todavía no existe al compilar este lote.
EXEC sys.sp_executesql N'
    SELECT * FROM EC3_PITR_Origen.dbo.Marcador ORDER BY Codigo;
    SELECT * FROM EC3_PITR_Recuperada.dbo.Marcador ORDER BY Codigo;
    IF (SELECT COUNT_BIG(*) FROM EC3_PITR_Recuperada.dbo.Marcador)<>4
       OR NOT EXISTS(SELECT 1 FROM EC3_PITR_Recuperada.dbo.Marcador WHERE Codigo=4)
       OR EXISTS(SELECT 1 FROM EC3_PITR_Origen.dbo.Marcador WHERE Codigo=4)
          THROW 51303,N''Falló la comprobación de recuperación del registro 4.'',1;
    DBCC CHECKDB (EC3_PITR_Recuperada) WITH NO_INFOMSGS;';
SELECT @RtoMs AS DuracionRestauracionMs,@Corte AS InstanteRecuperado,
       state_desc,user_access_desc FROM sys.databases WHERE name=N'EC3_PITR_Recuperada';
GO
