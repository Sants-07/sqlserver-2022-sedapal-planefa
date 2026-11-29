USE msdb;
GO
DECLARE @Base sysname=N'SEDAPAL_EC3'; -- coincidir con 03
DECLARE @Job sysname=N'EC3 - Log automatico - '+@Base;
SELECT j.name,j.enabled, s.name AS Agenda,s.enabled AS AgendaActiva,s.freq_subday_interval AS Minutos
FROM dbo.sysjobs j JOIN dbo.sysjobschedules js ON js.job_id=j.job_id
JOIN dbo.sysschedules s ON s.schedule_id=js.schedule_id WHERE j.name=@Job;
SELECT TOP (1) a.run_requested_date,a.start_execution_date,a.stop_execution_date,
       a.run_requested_source AS Origen_1_Programador_4_Usuario
FROM dbo.sysjobactivity a JOIN dbo.sysjobs j ON j.job_id=a.job_id
WHERE j.name=@Job AND a.run_requested_date IS NOT NULL ORDER BY a.session_id DESC;
SELECT TOP (12) msdb.dbo.agent_datetime(h.run_date,h.run_time) AS InicioServidor,
       h.step_id,h.run_status,h.message
FROM dbo.sysjobhistory h JOIN dbo.sysjobs j ON j.job_id=h.job_id
WHERE j.name=@Job AND h.step_id=0 ORDER BY h.instance_id DESC;
SELECT TOP (12) b.backup_start_date,b.backup_finish_date,b.type AS Tipo_L_Log,
       b.first_lsn,b.last_lsn,b.has_backup_checksums,m.physical_device_name
FROM dbo.backupset b JOIN dbo.backupmediafamily m ON m.media_set_id=b.media_set_id
WHERE b.database_name=@Base AND b.type='L' AND m.physical_device_name LIKE N'%[_]AutoLog[_]%.trn'
ORDER BY b.backup_set_id DESC;
GO
-- Al terminar se puede deshabilitar el job desde SSMS > SQL Server Agent > Jobs.
