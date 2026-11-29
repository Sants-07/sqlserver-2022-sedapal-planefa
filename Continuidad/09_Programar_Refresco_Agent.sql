-- Job nocturno de laboratorio. Ejecutar con SQL Server Agent iniciado.
USE msdb;
GO
DECLARE @Base sysname=N'SEDAPAL_EC3'; -- alternativa PLANEFA_SJM_EC3
DECLARE @Comando nvarchar(500)=CASE @Base
    WHEN N'SEDAPAL_EC3' THEN N'EXEC dbo.usp_RefrescarAnalitica;'
    WHEN N'PLANEFA_SJM_EC3' THEN N'EXEC dbo.usp_RefrescarSupervisionAnalitica;' END;
IF DB_ID(@Base) IS NULL OR @Comando IS NULL THROW 51600,N'Instale el caso correcto.',1;
IF NOT EXISTS(SELECT 1 FROM sys.dm_server_services WHERE servicename LIKE 'SQL Server Agent%' AND status=4)
    THROW 51601,N'Inicie SQL Server Agent.',1;
DECLARE @Nombre sysname=N'EC3 - Refresco analitico - '+@Base;
IF EXISTS(SELECT 1 FROM dbo.sysjobs WHERE name=@Nombre)
    THROW 51602,N'El job ya existe.',1;
DECLARE @Job uniqueidentifier;
BEGIN TRY
    BEGIN TRAN;
    EXEC dbo.sp_add_job @job_name=@Nombre,@enabled=1,@job_id=@Job OUTPUT;
    EXEC dbo.sp_add_jobstep @job_id=@Job,@step_name=N'Refrescar reporte',
         @subsystem=N'TSQL',@database_name=@Base,@command=@Comando;
    EXEC dbo.sp_add_jobschedule @job_id=@Job,@name=N'Diario 0100',
         @freq_type=4,@freq_interval=1,@active_start_time=010000;
    EXEC dbo.sp_add_jobserver @job_id=@Job;
    COMMIT;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
END CATCH;
