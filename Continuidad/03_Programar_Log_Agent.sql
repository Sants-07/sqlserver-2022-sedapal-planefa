-- SSMS normal. Seleccionar la base del caso. El job corre sin SSMS abierto.
USE msdb;
GO
DECLARE @Base sysname=N'SEDAPAL_EC3'; -- alternativa: PLANEFA_SJM_EC3
DECLARE @Minutos int=1; -- presentación. Para operación registrar el intervalo de 5 min.
DECLARE @Carpeta nvarchar(260)=CONVERT(nvarchar(260),SERVERPROPERTY('InstanceDefaultBackupPath'));
IF @Base NOT IN (N'SEDAPAL_EC3',N'PLANEFA_SJM_EC3') OR DB_ID(@Base) IS NULL
    THROW 51200,N'Seleccione una base EC3 instalada.',1;
IF NOT EXISTS(SELECT 1 FROM sys.dm_server_services WHERE servicename LIKE 'SQL Server Agent%' AND status=4)
    THROW 51201,N'Inicie SQL Server Agent. Express no incluye el servicio.',1;
IF (SELECT recovery_model_desc FROM sys.databases WHERE name=@Base)<>'FULL'
    THROW 51202,N'Se requiere recuperación FULL.',1;
IF @Minutos NOT BETWEEN 1 AND 59 OR @Carpeta IS NULL
    THROW 51203,N'Revise el intervalo y la ruta de respaldos.',1;
IF RIGHT(@Carpeta,1) NOT IN (NCHAR(92),N'/')
    SET @Carpeta+=CASE WHEN @Carpeta LIKE N'%/%' THEN N'/' ELSE NCHAR(92) END;

DECLARE @Nombre sysname=N'EC3 - Log automatico - '+@Base;
IF EXISTS(SELECT 1 FROM dbo.sysjobs WHERE name=@Nombre)
    THROW 51204,N'El job ya existe. Revise su programación en SSMS.',1;

DECLARE @Full nvarchar(4000)=@Carpeta+@Base+N'_AgentBase_'+CONVERT(nvarchar(36),NEWID())+N'.bak';
BACKUP DATABASE @Base TO DISK=@Full WITH INIT,CHECKSUM,STATS=10;
RESTORE VERIFYONLY FROM DISK=@Full WITH CHECKSUM;
DECLARE @Lote nvarchar(max)=N'DECLARE @archivo nvarchar(4000)=N'''
    +REPLACE(@Carpeta+@Base+N'_AutoLog_',N'''',N'''''')
    +N'''+CONVERT(nvarchar(36),NEWID())+N''.trn'';
    BACKUP LOG '+QUOTENAME(@Base)+N' TO DISK=@archivo WITH INIT,CHECKSUM,STATS=10;';
DECLARE @Job uniqueidentifier;
BEGIN TRY
    BEGIN TRAN;
    EXEC dbo.sp_add_job @job_name=@Nombre,@enabled=1,@job_id=@Job OUTPUT;
    EXEC dbo.sp_add_jobstep @job_id=@Job,@step_name=N'BACKUP LOG a archivo TRN',
         @subsystem=N'TSQL',@database_name=N'master',@command=@Lote,
         @retry_attempts=1,@retry_interval=1;
    EXEC dbo.sp_add_jobschedule @job_id=@Job,@name=N'Intervalo automatico',
         @enabled=1,@freq_type=4,@freq_interval=1,@freq_subday_type=4,
         @freq_subday_interval=@Minutos,@active_start_time=000000,@active_end_time=235959;
    EXEC dbo.sp_add_jobserver @job_id=@Job;
    COMMIT;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
END CATCH;
SELECT @Nombre AS JobCreado,@Minutos AS IntervaloMinutos,@Full AS BackupFullInicial;
GO
