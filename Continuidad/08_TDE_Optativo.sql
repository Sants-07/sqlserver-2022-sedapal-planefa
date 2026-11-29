:ON ERROR EXIT
-- SQLCMD Mode. Opcional en Developer/Standard/Enterprise.
-- Edite las dos frases en una copia privada; no entregue el script con secretos reales.
-- Ejecutar después de la demo PITR. TDE exige conservar el certificado y la clave recuperable.
USE master;
GO
DECLARE @ClaveMaster nvarchar(128)=N'REEMPLAZAR_MASTER';
DECLARE @ClaveArchivo nvarchar(128)=N'REEMPLAZAR_ARCHIVO';
IF CONVERT(int,SERVERPROPERTY('EngineEdition')) NOT IN (2,3)
    OR CONVERT(nvarchar(128),SERVERPROPERTY('Edition')) LIKE 'Web%'
    THROW 51500,N'Esta edición no admite TDE en el laboratorio.',1;
IF DB_ID(N'SEDAPAL_EC3') IS NULL THROW 51501,N'Instale SEDAPAL primero.',1;
IF @ClaveMaster=N'REEMPLAZAR_MASTER' OR @ClaveArchivo=N'REEMPLAZAR_ARCHIVO'
    THROW 51502,N'Configure claves privadas y distintas en una copia local.',1;
IF @ClaveMaster=@ClaveArchivo OR LEN(@ClaveMaster)<16 OR LEN(@ClaveArchivo)<16
    THROW 51503,N'Use dos frases distintas de al menos 16 caracteres.',1;
IF EXISTS(SELECT 1 FROM sys.certificates WHERE name=N'EC3_TDE_Sedapal')
    THROW 51504,N'Ya existe el certificado. Revise el estado antes de repetir.',1;
DECLARE @Path nvarchar(260)=CONVERT(nvarchar(260),SERVERPROPERTY('InstanceDefaultBackupPath'));
IF @Path IS NULL THROW 51505,N'Revise la carpeta de respaldo.',1;
IF RIGHT(@Path,1) NOT IN (NCHAR(92),N'/') SET @Path+=CASE WHEN @Path LIKE N'%/%' THEN N'/' ELSE NCHAR(92) END;
DECLARE @Tag nvarchar(36)=CONVERT(nvarchar(36),NEWID());
DECLARE @Cer nvarchar(4000)=@Path+N'EC3_TDE_'+@Tag+N'.cer',
        @Key nvarchar(4000)=@Path+N'EC3_TDE_'+@Tag+N'.pvk';
DECLARE @Sql nvarchar(max);
IF NOT EXISTS(SELECT 1 FROM sys.symmetric_keys WHERE name=N'##MS_DatabaseMasterKey##')
BEGIN
    SET @Sql=N'CREATE MASTER KEY ENCRYPTION BY PASSWORD=N'''+REPLACE(@ClaveMaster,N'''',N'''''')+N''';';
    EXEC sys.sp_executesql @Sql;
END;
CREATE CERTIFICATE EC3_TDE_Sedapal WITH SUBJECT='Certificado TDE SEDAPAL de laboratorio';
SET @Sql=N'BACKUP CERTIFICATE EC3_TDE_Sedapal TO FILE=N'''+REPLACE(@Cer,N'''',N'''''')
    +N''' WITH PRIVATE KEY(FILE=N'''+REPLACE(@Key,N'''',N'''''')
    +N''', ENCRYPTION BY PASSWORD=N'''+REPLACE(@ClaveArchivo,N'''',N'''''')+N''');';
EXEC sys.sp_executesql @Sql;
SELECT @Cer AS Certificado,@Key AS ClavePrivadaCifrada;
GO
USE SEDAPAL_EC3;
GO
CREATE DATABASE ENCRYPTION KEY WITH ALGORITHM=AES_256
ENCRYPTION BY SERVER CERTIFICATE EC3_TDE_Sedapal;
ALTER DATABASE SEDAPAL_EC3 SET ENCRYPTION ON;
GO
SELECT DB_NAME(database_id) AS Base,encryption_state,encryption_state_desc,percent_complete
FROM sys.dm_database_encryption_keys WHERE database_id=DB_ID();
GO
