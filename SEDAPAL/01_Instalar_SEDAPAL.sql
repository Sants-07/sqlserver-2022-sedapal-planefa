:ON ERROR EXIT
-- SSMS > Query > SQLCMD Mode. Servidor de laboratorio, permisos sysadmin.
USE master;
GO
IF DB_ID(N'SEDAPAL_EC3') IS NOT NULL
    THROW 50000, N'La base de laboratorio ya existe. Instalación cancelada.', 1;
CREATE DATABASE [SEDAPAL_EC3];
GO
ALTER DATABASE [SEDAPAL_EC3] SET COMPATIBILITY_LEVEL = 160;
ALTER DATABASE [SEDAPAL_EC3] SET RECOVERY FULL;
ALTER DATABASE [SEDAPAL_EC3] SET QUERY_STORE = ON (OPERATION_MODE = READ_WRITE, QUERY_CAPTURE_MODE = ALL);
ALTER DATABASE [SEDAPAL_EC3] SET READ_COMMITTED_SNAPSHOT ON;
ALTER DATABASE [SEDAPAL_EC3] SET ALLOW_SNAPSHOT_ISOLATION ON;
GO
DECLARE @path nvarchar(4000) = CONVERT(nvarchar(4000), SERVERPROPERTY('InstanceDefaultDataPath'));
IF RIGHT(@path, 1) NOT IN (N'\', N'/')
    SET @path += CASE WHEN @path LIKE N'%/%' THEN N'/' ELSE N'\' END;
ALTER DATABASE [SEDAPAL_EC3] ADD FILEGROUP FG_ACT;
ALTER DATABASE [SEDAPAL_EC3] ADD FILEGROUP FG_HIST;
IF @path IS NULL THROW 50001, N'Revise la ruta de datos de la instancia.', 1;
DECLARE @sql nvarchar(max) =
    N'ALTER DATABASE [SEDAPAL_EC3] ADD FILE (NAME = SEDAPAL_EC3_ACT, FILENAME = '
    + N'N''' + REPLACE(@path + N'SEDAPAL_EC3_ACT.ndf', N'''', N'''''') + N'''' + N', SIZE = 16MB, FILEGROWTH = 16MB) TO FILEGROUP FG_ACT;'
    + N'ALTER DATABASE [SEDAPAL_EC3] ADD FILE (NAME = SEDAPAL_EC3_HIST, FILENAME = '
    + N'N''' + REPLACE(@path + N'SEDAPAL_EC3_HIST.ndf', N'''', N'''''') + N'''' + N', SIZE = 16MB, FILEGROWTH = 16MB) TO FILEGROUP FG_HIST;';
IF @sql IS NULL THROW 50001, N'Revise la ruta de datos de la instancia.', 1;
EXEC sys.sp_executesql @sql;
ALTER DATABASE [SEDAPAL_EC3] MODIFY FILEGROUP FG_ACT DEFAULT;
GO
USE [SEDAPAL_EC3];
GO
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;
GO

-- Caso académico ODS 6. Toda la carga incluida es sintética.
CREATE TABLE dbo.Planta (
    PlantaID int NOT NULL CONSTRAINT PK_Planta PRIMARY KEY CLUSTERED,
    Codigo varchar(12) NOT NULL UNIQUE,
    Nombre nvarchar(80) NOT NULL,
    Fuente nvarchar(80) NOT NULL,
    Contacto varchar(120) MASKED WITH (FUNCTION = 'email()') NOT NULL
);
CREATE TABLE dbo.Produccion (
    ProduccionID bigint IDENTITY CONSTRAINT PK_Produccion PRIMARY KEY CLUSTERED,
    PlantaID int NOT NULL REFERENCES dbo.Planta(PlantaID),
    Fecha date NOT NULL,
    Turno tinyint NOT NULL CONSTRAINT CK_Produccion_Turno CHECK (Turno BETWEEN 1 AND 96),
    VolumenM3 decimal(14,2) NOT NULL CONSTRAINT CK_Produccion_Volumen CHECK (VolumenM3 >= 0),
    Estado varchar(12) NOT NULL CONSTRAINT CK_Produccion_Estado CHECK (Estado IN ('VALIDADO','PENDIENTE')),
    RegistradoUTC datetime2(3) NOT NULL CONSTRAINT DF_Produccion_Registro DEFAULT SYSUTCDATETIME(),
    CONSTRAINT UQ_Produccion_Grano UNIQUE (PlantaID, Fecha, Turno)
);
INSERT dbo.Planta VALUES
 (1,'ATARJEA',N'La Atarjea',N'Río Rímac','atarjea@example.invalid'),
 (2,'PROVISUR',N'Provisur',N'Agua de mar','provisur@example.invalid'),
 (3,'NORTE',N'Planta Norte (simulada)',N'Fuente de laboratorio','norte@example.invalid');
-- 3 plantas × 400 fechas × 96 intervalos simulados = 115 200 lecturas.
WITH Digito AS (
    SELECT n FROM (VALUES(0),(1),(2),(3),(4),(5),(6),(7),(8),(9)) v(n)
), Numeros AS (
    SELECT a.n + b.n*10 + c.n*100 AS n FROM Digito a CROSS JOIN Digito b CROSS JOIN Digito c
)
INSERT dbo.Produccion (PlantaID, Fecha, Turno, VolumenM3, Estado)
SELECT p.PlantaID, DATEADD(day,d.n,CONVERT(date,'20251001',112)), t.n+1,
       CONVERT(decimal(14,2), 500 + p.PlantaID*35 + (d.n*41+t.n*7)%300),
       CASE WHEN (d.n+t.n)%11=0 THEN 'PENDIENTE' ELSE 'VALIDADO' END
FROM dbo.Planta p CROSS JOIN Numeros d CROSS JOIN Numeros t
WHERE d.n<400 AND t.n<96;
GO
CREATE PARTITION FUNCTION PF_ProduccionFecha (date)
AS RANGE RIGHT FOR VALUES ('20250101', '20260101', '20270101');
GO
CREATE PARTITION SCHEME PS_ProduccionFecha AS PARTITION PF_ProduccionFecha
TO (FG_HIST, FG_HIST, FG_ACT, FG_ACT);
GO
CREATE TABLE dbo.ProduccionAnalitica (
    ProduccionID bigint NOT NULL,
    PlantaID int NOT NULL,
    Fecha date NOT NULL,
    Turno tinyint NOT NULL,
    VolumenM3 decimal(14,2) NOT NULL,
    Estado varchar(12) NOT NULL,
    CONSTRAINT PK_ProduccionAnalitica PRIMARY KEY NONCLUSTERED (Fecha, ProduccionID)
        ON PS_ProduccionFecha(Fecha)
) ON PS_ProduccionFecha(Fecha);
CREATE CLUSTERED COLUMNSTORE INDEX CCI_ProduccionAnalitica
ON dbo.ProduccionAnalitica ON PS_ProduccionFecha(Fecha);
GO
CREATE TABLE dbo.AuditoriaProduccion (
    AuditoriaID bigint IDENTITY PRIMARY KEY,
    ProduccionID bigint NOT NULL,
    Accion char(1) NOT NULL,
    ValorAnterior decimal(14,2) NULL,
    ValorNuevo decimal(14,2) NULL,
    EstadoAnterior varchar(12) NULL,
    EstadoNuevo varchar(12) NULL,
    ModificadoUTC datetime2(3) NOT NULL DEFAULT SYSUTCDATETIME(),
    UsuarioBD sysname NOT NULL DEFAULT USER_NAME(),
    LoginOriginal sysname NOT NULL DEFAULT ORIGINAL_LOGIN()
);
GO
CREATE TRIGGER dbo.tr_Produccion_Auditoria ON dbo.Produccion
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    SET NOCOUNT ON;
    INSERT dbo.AuditoriaProduccion
         (ProduccionID, Accion, ValorAnterior, ValorNuevo, EstadoAnterior, EstadoNuevo)
    SELECT COALESCE(i.ProduccionID,d.ProduccionID),
           CASE WHEN d.ProduccionID IS NULL THEN 'I' WHEN i.ProduccionID IS NULL THEN 'D' ELSE 'U' END,
           d.VolumenM3, i.VolumenM3, d.Estado, i.Estado
    FROM inserted i FULL JOIN deleted d ON i.ProduccionID=d.ProduccionID;
END;
GO
CREATE FUNCTION dbo.fn_ResumenProduccion(@Desde date, @HastaExclusiva date)
RETURNS TABLE AS RETURN (
    SELECT PlantaID, COUNT_BIG(*) AS Mediciones, SUM(VolumenM3) AS VolumenM3
    FROM dbo.Produccion WHERE Fecha>=@Desde AND Fecha<@HastaExclusiva AND Estado='VALIDADO'
    GROUP BY PlantaID
);
GO
CREATE PROCEDURE dbo.usp_RegistrarProduccion
    @PlantaID int, @Fecha date, @Turno tinyint, @VolumenM3 decimal(14,2)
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
        BEGIN TRANSACTION;
        INSERT dbo.Produccion(PlantaID,Fecha,Turno,VolumenM3,Estado)
        VALUES(@PlantaID,@Fecha,@Turno,@VolumenM3,'PENDIENTE');
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO
CREATE TABLE dbo.ProduccionDiaria (
    PlantaID int NOT NULL, Fecha date NOT NULL, Estado varchar(12) NOT NULL,
    Mediciones bigint NOT NULL, VolumenM3 decimal(28,2) NOT NULL,
    CONSTRAINT PK_ProduccionDiaria PRIMARY KEY (PlantaID,Fecha,Estado)
);
GO
CREATE PROCEDURE dbo.usp_RefrescarAnalitica
WITH EXECUTE AS OWNER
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
        TRUNCATE TABLE dbo.ProduccionAnalitica;
        INSERT dbo.ProduccionAnalitica(ProduccionID,PlantaID,Fecha,Turno,VolumenM3,Estado)
        SELECT ProduccionID,PlantaID,Fecha,Turno,VolumenM3,Estado
        FROM dbo.Produccion WITH (READCOMMITTED);
        DELETE FROM dbo.ProduccionDiaria;
        INSERT dbo.ProduccionDiaria(PlantaID,Fecha,Estado,Mediciones,VolumenM3)
        SELECT PlantaID,Fecha,Estado,COUNT_BIG(*),SUM(VolumenM3)
        FROM dbo.ProduccionAnalitica GROUP BY PlantaID,Fecha,Estado;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO
EXEC dbo.usp_RefrescarAnalitica;
GO
-- La vista indexada agrega la tabla diaria de reportes, separada de la tabla con RLS.
CREATE VIEW dbo.v_ConteoDiario WITH SCHEMABINDING AS
SELECT PlantaID, Fecha, SUM(Mediciones) AS Cantidad, COUNT_BIG(*) AS GruposEstado
FROM dbo.ProduccionDiaria
GROUP BY PlantaID, Fecha;
GO
CREATE UNIQUE CLUSTERED INDEX CUX_ConteoDiario
ON dbo.v_ConteoDiario(PlantaID,Fecha);
GO
CREATE ROLE rol_operador;
CREATE ROLE rol_analista;
CREATE ROLE rol_auditor;
CREATE ROLE rol_carga;
CREATE USER operador_atarjea WITHOUT LOGIN;
CREATE USER analista_demo WITHOUT LOGIN;
CREATE USER auditor_demo WITHOUT LOGIN;
ALTER ROLE rol_operador ADD MEMBER operador_atarjea;
ALTER ROLE rol_analista ADD MEMBER analista_demo;
ALTER ROLE rol_auditor ADD MEMBER auditor_demo;
GRANT SELECT ON dbo.Produccion TO rol_operador;
GRANT SELECT ON dbo.Planta TO rol_operador;
GRANT EXECUTE ON dbo.usp_RegistrarProduccion TO rol_operador;
GRANT SELECT ON dbo.ProduccionAnalitica TO rol_analista;
GRANT SELECT ON dbo.v_ConteoDiario TO rol_analista;
GRANT SELECT ON dbo.AuditoriaProduccion TO rol_auditor;
GRANT EXECUTE ON dbo.usp_RefrescarAnalitica TO rol_carga;
GO
CREATE SCHEMA seguridad AUTHORIZATION dbo;
GO
CREATE TABLE seguridad.AccesoPlanta (
    Usuario sysname NOT NULL, PlantaID int NOT NULL REFERENCES dbo.Planta(PlantaID),
    CONSTRAINT PK_AccesoPlanta PRIMARY KEY (Usuario,PlantaID)
);
INSERT seguridad.AccesoPlanta (Usuario,PlantaID) VALUES(N'operador_atarjea',1);
GO
CREATE FUNCTION seguridad.fn_Planta(@PlantaID int)
RETURNS TABLE WITH SCHEMABINDING AS RETURN
    SELECT 1 AS Permitido WHERE USER_NAME() = N'dbo'
        OR EXISTS (SELECT 1 FROM seguridad.AccesoPlanta AS a
                   WHERE a.PlantaID=@PlantaID AND a.Usuario=USER_NAME());
GO
CREATE SECURITY POLICY seguridad.PoliticaProduccion
ADD FILTER PREDICATE seguridad.fn_Planta(PlantaID) ON dbo.Produccion,
ADD BLOCK PREDICATE seguridad.fn_Planta(PlantaID) ON dbo.Produccion AFTER INSERT,
ADD BLOCK PREDICATE seguridad.fn_Planta(PlantaID) ON dbo.Produccion AFTER UPDATE
WITH (STATE=ON);
GO
SELECT COUNT_BIG(*) AS FilasOLTP FROM dbo.Produccion;
SELECT COUNT_BIG(*) AS FilasOLAP FROM dbo.ProduccionAnalitica;
GO
