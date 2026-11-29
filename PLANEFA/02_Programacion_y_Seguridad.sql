:ON ERROR EXIT
USE PLANEFA_SJM_EC3;
GO
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;
GO

ALTER TABLE dbo.ENTIDAD_EFA ALTER COLUMN CorreoContacto ADD MASKED WITH (FUNCTION = 'email()');
ALTER TABLE dbo.SUPERVISION_PLANEFA ADD CONSTRAINT CK_PLANEFA_Valor
CHECK (ValorMedido IS NULL OR ValorMedido >= 0);
CREATE TABLE dbo.AuditoriaSupervision (
    AuditoriaID bigint IDENTITY PRIMARY KEY, SupervisionID int NOT NULL,
    Accion char(1) NOT NULL, EstadoAnterior varchar(25) NULL, EstadoNuevo varchar(25) NULL,
    FechaUTC datetime2(3) NOT NULL DEFAULT SYSUTCDATETIME(),
    UsuarioBD sysname NOT NULL DEFAULT USER_NAME(), LoginOriginal sysname NOT NULL DEFAULT ORIGINAL_LOGIN()
);
CREATE ROLE rol_inspector;
CREATE ROLE rol_analista;
CREATE ROLE rol_auditor;
CREATE USER inspector_demo WITHOUT LOGIN;
ALTER ROLE rol_inspector ADD MEMBER inspector_demo;
GRANT SELECT ON dbo.SUPERVISION_PLANEFA TO rol_inspector;
GRANT SELECT ON dbo.ENTIDAD_EFA TO rol_inspector;
GRANT SELECT ON dbo.SUPERVISION_PLANEFA_PARTICIONADA TO rol_analista;
GRANT SELECT ON dbo.AuditoriaSupervision TO rol_auditor;
GO
CREATE FUNCTION dbo.fn_ResumenSupervision(@Desde datetime2(0), @Hasta datetime2(0))
RETURNS TABLE AS RETURN (
 SELECT AspectoID, COUNT_BIG(*) AS Inspecciones FROM dbo.SUPERVISION_PLANEFA
 WHERE FechaSupervision>=@Desde AND FechaSupervision<@Hasta GROUP BY AspectoID
);
GO
CREATE TRIGGER dbo.tr_AuditoriaSupervision ON dbo.SUPERVISION_PLANEFA
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    SET NOCOUNT ON;
    INSERT dbo.AuditoriaSupervision(SupervisionID,Accion,EstadoAnterior,EstadoNuevo)
    SELECT COALESCE(i.SupervisionID,d.SupervisionID),
        CASE WHEN d.SupervisionID IS NULL THEN 'I' WHEN i.SupervisionID IS NULL THEN 'D' ELSE 'U' END,
        d.EstadoSupervision,i.EstadoSupervision
    FROM inserted i FULL JOIN deleted d ON i.SupervisionID=d.SupervisionID;
END;
GO
CREATE PROCEDURE dbo.usp_CambiarEstadoSupervision @Id int,@Estado varchar(25)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET ANSI_PADDING ON;
    SET ANSI_WARNINGS ON;
    SET ARITHABORT ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET NUMERIC_ROUNDABORT OFF;
    BEGIN TRY
        BEGIN TRAN;
        UPDATE dbo.SUPERVISION_PLANEFA SET EstadoSupervision=@Estado WHERE SupervisionID=@Id;
        IF @@ROWCOUNT=0 THROW 51101,N'Supervisión inexistente o fuera de alcance.',1;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO
GRANT EXECUTE ON dbo.usp_CambiarEstadoSupervision TO rol_inspector;
GO
CREATE SCHEMA seguridad AUTHORIZATION dbo;
GO
CREATE FUNCTION seguridad.fn_Entidad(@Ruc char(11))
RETURNS TABLE WITH SCHEMABINDING AS RETURN
SELECT 1 AS Permitido WHERE USER_NAME()=N'dbo'
 OR (@Ruc='20131378204' AND USER_NAME()=N'inspector_demo');
GO
CREATE SECURITY POLICY seguridad.PoliticaSupervision
ADD FILTER PREDICATE seguridad.fn_Entidad(RUC_Entidad) ON dbo.SUPERVISION_PLANEFA,
ADD BLOCK PREDICATE seguridad.fn_Entidad(RUC_Entidad) ON dbo.SUPERVISION_PLANEFA AFTER UPDATE;
GO
CREATE VIEW dbo.v_LocalesPorTipo WITH SCHEMABINDING AS
SELECT TipoEstablecimientoID,COUNT_BIG(*) AS Total FROM dbo.ESTABLECIMIENTO
GROUP BY TipoEstablecimientoID;
GO
CREATE UNIQUE CLUSTERED INDEX CUX_LocalesPorTipo ON dbo.v_LocalesPorTipo(TipoEstablecimientoID);
CREATE NONCLUSTERED COLUMNSTORE INDEX NCCI_SupervisionAnalitica ON dbo.SUPERVISION_PLANEFA_PARTICIONADA
(FechaSupervision, AnioFiscal, EstadoSupervision, ValorMedido)
ON PS_Supervision_Fecha(FechaSupervision);
GO
CREATE PROCEDURE dbo.usp_RefrescarSupervisionAnalitica
WITH EXECUTE AS OWNER
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRAN;
        TRUNCATE TABLE dbo.SUPERVISION_PLANEFA_PARTICIONADA;
        INSERT dbo.SUPERVISION_PLANEFA_PARTICIONADA
        (SupervisionID, FechaSupervision, AnioFiscal, MesReportado, RUC_Entidad,
         EstablecimientoID, AspectoID, ModalidadID, InstrumentoID, ValorMedido, EstadoSupervision)
        SELECT SupervisionID, FechaSupervision, AnioFiscal, MesReportado, RUC_Entidad,
         EstablecimientoID, AspectoID, ModalidadID, InstrumentoID, ValorMedido, EstadoSupervision
        FROM dbo.SUPERVISION_PLANEFA;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO
SELECT * FROM dbo.fn_ResumenSupervision('20260101','20270101');
SELECT TOP (12) * FROM dbo.v_LocalesPorTipo WITH (NOEXPAND);
-- Prueba reversible del cambio y su auditoría.
BEGIN TRY
    BEGIN TRAN;
    EXEC dbo.usp_CambiarEstadoSupervision 1,'ARCHIVADA';
    SELECT * FROM dbo.AuditoriaSupervision WHERE SupervisionID=1;
    ROLLBACK;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
END CATCH;
EXECUTE AS USER='inspector_demo';
SELECT RazonSocial,CorreoContacto FROM dbo.ENTIDAD_EFA;
SELECT DISTINCT RUC_Entidad FROM dbo.SUPERVISION_PLANEFA;
REVERT;
GO
SELECT name,type_desc,size/128.0 AS MB FROM sys.database_files;
SELECT name,value_in_use FROM sys.configurations WHERE name='max server memory (MB)';
GO
