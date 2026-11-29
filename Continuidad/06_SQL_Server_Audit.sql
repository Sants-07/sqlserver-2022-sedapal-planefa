:ON ERROR EXIT
-- SQLCMD Mode; administrador. Inicializa SQL Server Audit de laboratorio sobre SEDAPAL.
USE master;
GO
IF EXISTS (SELECT 1 FROM sys.server_audits WHERE name=N'EC3_Sedapal_Audit')
    THROW 51400,N'La auditoría EC3 ya existe. Ejecute solo el último bloque para consultar.',1;
DECLARE @Path nvarchar(260)=CONVERT(nvarchar(260),SERVERPROPERTY('InstanceDefaultBackupPath'));
IF @Path IS NULL THROW 51401,N'Defina una ruta de auditoría accesible al servicio.',1;
IF RIGHT(@Path,1) NOT IN (NCHAR(92),N'/')
    SET @Path+=CASE WHEN @Path LIKE N'%/%' THEN N'/' ELSE NCHAR(92) END;
DECLARE @Sql nvarchar(max)=N'CREATE SERVER AUDIT EC3_Sedapal_Audit TO FILE (FILEPATH=N'''
    +REPLACE(@Path,N'''',N'''''')+N''', MAXSIZE=32 MB, MAX_ROLLOVER_FILES=4)
    WITH (QUEUE_DELAY=1000,ON_FAILURE=CONTINUE);';
EXEC sys.sp_executesql @Sql;
ALTER SERVER AUDIT EC3_Sedapal_Audit WITH (STATE=ON);
GO
USE SEDAPAL_EC3;
GO
CREATE DATABASE AUDIT SPECIFICATION EC3_Sedapal_Datos FOR SERVER AUDIT EC3_Sedapal_Audit
ADD (SELECT, INSERT, UPDATE, DELETE ON OBJECT::dbo.Produccion BY public)
WITH (STATE=ON);
GO
SELECT TOP(1) ProduccionID,Fecha FROM dbo.Produccion ORDER BY ProduccionID;
WAITFOR DELAY '00:00:02';
GO
USE master;
DECLARE @archivo nvarchar(260)=(SELECT audit_file_path
 FROM sys.dm_server_audit_status WHERE name=N'EC3_Sedapal_Audit');
SELECT TOP(20) event_time, action_id,succeeded,database_name,object_name,session_server_principal_name,statement
FROM sys.fn_get_audit_file(@archivo,DEFAULT,DEFAULT)
WHERE database_name=N'SEDAPAL_EC3' AND object_name=N'Produccion' ORDER BY event_time DESC;
GO
