:ON ERROR EXIT
-- SSMS > Query > SQLCMD Mode. Servidor de laboratorio, permisos sysadmin.
USE master;
GO
IF DB_ID(N'PLANEFA_SJM_EC3') IS NOT NULL
    THROW 50000, N'La base de laboratorio ya existe. Instalación cancelada.', 1;
CREATE DATABASE [PLANEFA_SJM_EC3];
GO
ALTER DATABASE [PLANEFA_SJM_EC3] SET COMPATIBILITY_LEVEL = 160;
ALTER DATABASE [PLANEFA_SJM_EC3] SET RECOVERY FULL;
ALTER DATABASE [PLANEFA_SJM_EC3] SET QUERY_STORE = ON (OPERATION_MODE = READ_WRITE, QUERY_CAPTURE_MODE = ALL);
ALTER DATABASE [PLANEFA_SJM_EC3] SET READ_COMMITTED_SNAPSHOT ON;
ALTER DATABASE [PLANEFA_SJM_EC3] SET ALLOW_SNAPSHOT_ISOLATION ON;
GO
DECLARE @path nvarchar(4000) = CONVERT(nvarchar(4000), SERVERPROPERTY('InstanceDefaultDataPath'));
IF RIGHT(@path, 1) NOT IN (N'\', N'/')
    SET @path += CASE WHEN @path LIKE N'%/%' THEN N'/' ELSE N'\' END;
ALTER DATABASE [PLANEFA_SJM_EC3] ADD FILEGROUP FG_ACT;
ALTER DATABASE [PLANEFA_SJM_EC3] ADD FILEGROUP FG_HIST;
DECLARE @sql nvarchar(max) =
    N'ALTER DATABASE [PLANEFA_SJM_EC3] ADD FILE (NAME = PLANEFA_SJM_EC3_ACT, FILENAME = '
    + N'N''' + REPLACE(@path + N'PLANEFA_SJM_EC3_ACT.ndf', N'''', N'''''') + N'''' + N', SIZE = 16MB, FILEGROWTH = 16MB) TO FILEGROUP FG_ACT;'
    + N'ALTER DATABASE [PLANEFA_SJM_EC3] ADD FILE (NAME = PLANEFA_SJM_EC3_HIST, FILENAME = '
    + N'N''' + REPLACE(@path + N'PLANEFA_SJM_EC3_HIST.ndf', N'''', N'''''') + N'''' + N', SIZE = 16MB, FILEGROWTH = 16MB) TO FILEGROUP FG_HIST;';
IF @sql IS NULL THROW 50001, N'Revise la ruta de datos de la instancia.', 1;
EXEC sys.sp_executesql @sql;
ALTER DATABASE [PLANEFA_SJM_EC3] MODIFY FILEGROUP FG_ACT DEFAULT;
GO
USE [PLANEFA_SJM_EC3];
GO
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;
GO
-- 2. TABLAS MAESTRAS Y DIMENSIONALES
CREATE TABLE dbo.ENTIDAD_EFA (
    RUC_Entidad CHAR(11) NOT NULL,
    RazonSocial VARCHAR(150) NOT NULL,
    Ubigeo CHAR(6) NOT NULL,
    SectorGubernamental VARCHAR(80) NOT NULL,
    DireccionSede VARCHAR(200) NOT NULL,
    CorreoContacto VARCHAR(100) NULL,
    CONSTRAINT PK_EntidadEFA PRIMARY KEY CLUSTERED (RUC_Entidad)
);
GO

CREATE TABLE dbo.ASPECTO_AMBIENTAL (
    AspectoID INT IDENTITY(1,1) NOT NULL,
    CodigoAspecto VARCHAR(20) NOT NULL,
    NombreAspecto VARCHAR(50) NOT NULL,
    Descripcion VARCHAR(255) NULL,
    BaseLegal VARCHAR(150) NULL,
    CONSTRAINT PK_AspectoAmbiental PRIMARY KEY CLUSTERED (AspectoID),
    CONSTRAINT UQ_CodigoAspecto UNIQUE (CodigoAspecto)
);
GO

CREATE TABLE dbo.MODALIDAD_INSPECCION (
    ModalidadID INT IDENTITY(1,1) NOT NULL,
    CodigoModalidad VARCHAR(20) NOT NULL,
    NombreModalidad VARCHAR(30) NOT NULL,
    RequiereInstrumento BIT NOT NULL DEFAULT 0,
    CONSTRAINT PK_ModalidadInspeccion PRIMARY KEY CLUSTERED (ModalidadID),
    CONSTRAINT UQ_NombreModalidad UNIQUE (NombreModalidad)
);
GO

CREATE TABLE dbo.TIPO_ESTABLECIMIENTO (
    TipoEstablecimientoID INT IDENTITY(1,1) NOT NULL,
    CodigoTipo VARCHAR(20) NOT NULL,
    NombreTipo VARCHAR(80) NOT NULL,
    DescripcionRubro VARCHAR(200) NULL,
    CONSTRAINT PK_TipoEstablecimiento PRIMARY KEY CLUSTERED (TipoEstablecimientoID),
    CONSTRAINT UQ_NombreTipo UNIQUE (NombreTipo)
);
GO

CREATE TABLE dbo.INSTRUMENTO_MEDICION (
    InstrumentoID INT IDENTITY(1,1) NOT NULL,
    TipoInstrumento VARCHAR(50) NOT NULL,
    Marca VARCHAR(50) NOT NULL,
    Modelo VARCHAR(50) NOT NULL,
    NumeroSerie VARCHAR(50) NOT NULL,
    CertificadoCalibracion VARCHAR(50) NULL,
    FechaEmisionCalibracion DATE NULL,
    FechaVencimientoCalibracion DATE NULL,
    EstadoOperativo BIT NOT NULL DEFAULT 1,
    CONSTRAINT PK_InstrumentoMedicion PRIMARY KEY CLUSTERED (InstrumentoID),
    CONSTRAINT UQ_NumeroSerie UNIQUE (NumeroSerie)
);
GO

CREATE TABLE dbo.ESTABLECIMIENTO (
    EstablecimientoID INT IDENTITY(1,1) NOT NULL,
    TipoEstablecimientoID INT NOT NULL,
    RUC_Titular VARCHAR(20) NULL,
    RazonSocial VARCHAR(150) NULL,
    NombreComercial VARCHAR(150) NULL,
    DireccionReferencial VARCHAR(250) NOT NULL,
    ZonaSector VARCHAR(80) NULL,
    CoordenadasReferenciales VARCHAR(50) NULL,
    FechaRegistro DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT PK_Establecimiento PRIMARY KEY CLUSTERED (EstablecimientoID),
    CONSTRAINT FK_Establecimiento_Tipo FOREIGN KEY (TipoEstablecimientoID)
        REFERENCES dbo.TIPO_ESTABLECIMIENTO(TipoEstablecimientoID)
);
GO

-- 3. TABLA TRANSACCIONAL CENTRAL
CREATE TABLE dbo.SUPERVISION_PLANEFA (
    SupervisionID INT IDENTITY(1,1) NOT NULL,
    NumeroActa VARCHAR(30) NOT NULL,
    FechaSupervision DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    AnioFiscal SMALLINT NOT NULL DEFAULT 2026,
    MesReportado VARCHAR(20) NOT NULL,
    RUC_Entidad CHAR(11) NOT NULL,
    EstablecimientoID INT NOT NULL,
    AspectoID INT NOT NULL,
    ModalidadID INT NOT NULL,
    InstrumentoID INT NULL,
    ValorMedido DECIMAL(6,2) NULL,
    ObservacionesTecnicas VARCHAR(500) NULL,
    EstadoSupervision VARCHAR(25) NOT NULL DEFAULT 'EJECUTADA',
    CONSTRAINT PK_SupervisionPlanefa PRIMARY KEY CLUSTERED (SupervisionID),
    CONSTRAINT UQ_NumeroActa UNIQUE (NumeroActa),
    CONSTRAINT FK_Supervision_Entidad FOREIGN KEY (RUC_Entidad)
        REFERENCES dbo.ENTIDAD_EFA(RUC_Entidad),
    CONSTRAINT FK_Supervision_Establecimiento FOREIGN KEY (EstablecimientoID)
        REFERENCES dbo.ESTABLECIMIENTO(EstablecimientoID),
    CONSTRAINT FK_Supervision_Aspecto FOREIGN KEY (AspectoID)
        REFERENCES dbo.ASPECTO_AMBIENTAL(AspectoID),
    CONSTRAINT FK_Supervision_Modalidad FOREIGN KEY (ModalidadID)
        REFERENCES dbo.MODALIDAD_INSPECCION(ModalidadID),
    CONSTRAINT FK_Supervision_Instrumento FOREIGN KEY (InstrumentoID)
        REFERENCES dbo.INSTRUMENTO_MEDICION(InstrumentoID),
    CONSTRAINT CHK_MesReportado CHECK (MesReportado IN (
        'ENERO','FEBRERO','MARZO','ABRIL','MAYO','JUNIO',
        'JULIO','AGOSTO','SETIEMBRE','OCTUBRE','NOVIEMBRE','DICIEMBRE'
    )),
    CONSTRAINT CHK_EstadoSupervision CHECK (EstadoSupervision IN (
        'EJECUTADA','CON OBSERVACIONES','ARCHIVADA','SANCIONADA'
    ))
);
GO

-- ----------------------------------------------------------------------------
-- ESTRATEGIA DE INDEXACIÓN AVANZADA (SEMANA 10)
-- ----------------------------------------------------------------------------
CREATE NONCLUSTERED INDEX IX_Establecimiento_TipoEstablecimientoID 
ON dbo.ESTABLECIMIENTO(TipoEstablecimientoID) 
INCLUDE (NombreComercial, DireccionReferencial);
GO

-- Índices filtrados y cubrientes para evitar scans y Key Lookups
CREATE NONCLUSTERED INDEX IX_Supervision_Modalidad_ValorMedido 
ON dbo.SUPERVISION_PLANEFA(ModalidadID, ValorMedido DESC) 
INCLUDE (NumeroActa, MesReportado, EstablecimientoID, InstrumentoID);
GO

CREATE NONCLUSTERED INDEX IX_Supervision_Anio_Mes_Entidad 
ON dbo.SUPERVISION_PLANEFA(AnioFiscal, MesReportado, RUC_Entidad)
INCLUDE (EstablecimientoID, AspectoID, ModalidadID, EstadoSupervision);
GO

-- Índice filtrado: almacena únicamente supervisiones ejecutadas.
CREATE NONCLUSTERED INDEX IX_Supervision_Ejecutadas
ON dbo.SUPERVISION_PLANEFA(AnioFiscal, MesReportado)
INCLUDE (NumeroActa, EstablecimientoID, RUC_Entidad, ValorMedido, FechaSupervision)
WHERE EstadoSupervision = 'EJECUTADA';
GO

-- Índice adicional para búsquedas por fecha y estado.
CREATE NONCLUSTERED INDEX IX_Supervision_Fecha_Estado
ON dbo.SUPERVISION_PLANEFA(FechaSupervision, EstadoSupervision)
INCLUDE (NumeroActa, RUC_Entidad, EstablecimientoID);
GO

-- 4. POBLADO DE CATALOGOS MAESTROS
INSERT INTO dbo.ENTIDAD_EFA (RUC_Entidad, RazonSocial, Ubigeo, SectorGubernamental, DireccionSede, CorreoContacto)
VALUES ('20131378204', 'Municipalidad Distrital de San Juan de Miraflores', '150141', 'Gobierno Local / EFA', 'Av. Belisario Suárez N° 1075 - SJM', 'gestionambiental@munisjm.gob.pe');

INSERT INTO dbo.ASPECTO_AMBIENTAL (CodigoAspecto, NombreAspecto, Descripcion, BaseLegal)
VALUES 
('RESIDUOS', 'Residuos Sólidos', 'Control de almacenamiento y disposición de residuos en comercios', 'D.L. N° 1278 - Ley de Gestión Integral de Residuos Sólidos'),
('RUIDO', 'Emisiones Sonoras', 'Medición de niveles de presión sonora y decibeles en vía pública', 'D.S. N° 085-2003-PCM - Estándares de Calidad Ambiental para Ruido'),
('VERTIMIENTO', 'Aguas Residuales', 'Fiscalización de vertimientos de efluentes no autorizados', 'D.S. N° 004-2017-MINAM - Estándares de Calidad Ambiental para Agua'),
('EMISIONES', 'Material Particulado y Gases', 'Control de emisiones atmosféricas en talleres y pollerías', 'D.S. N° 003-2017-MINAM - ECA para Aire');

INSERT INTO dbo.MODALIDAD_INSPECCION (CodigoModalidad, NombreModalidad, RequiereInstrumento)
VALUES 
('MOD_OCULAR', 'OCULAR', 0),
('MOD_INSTRUM', 'INSTRUMENTAL', 1);

INSERT INTO dbo.TIPO_ESTABLECIMIENTO (CodigoTipo, NombreTipo, DescripcionRubro)
VALUES 
('RUB_MERCADO', 'MERCADO', 'Centros de abastos y galerías comerciales'),
('RUB_CONVENIENCIA', 'TIENDA DE CONVENIENCIA', 'Minimarkets y bodegas con atención extendida'),
('RUB_RESTAURANTE', 'RESTAURANT', 'Restaurantes, pollerías y locales de expendio de comidas'),
('RUB_CARWASH', 'CARWASH', 'Lavaderos de vehículos automotores'),
('RUB_RECICLA', 'RECICLADORA', 'Centros de acopio y segregación de residuos reciclables'),
('RUB_COMERCIO', 'NEGOCIO COMERCIAL', 'Locales comerciales y distribuidores varios');

INSERT INTO dbo.INSTRUMENTO_MEDICION (TipoInstrumento, Marca, Modelo, NumeroSerie, CertificadoCalibracion, FechaEmisionCalibracion, FechaVencimientoCalibracion, EstadoOperativo)
VALUES 
('SONOMETRO', 'SVANTEK', 'SVAN-971', 'SN-84920', 'CAL-INACAL-2025-091', '2025-10-15', '2026-10-15', 1);
GO

-- 5. POBLADO DE ESTABLECIMIENTOS (29 LOCALES ÚNICOS)
INSERT INTO dbo.ESTABLECIMIENTO (TipoEstablecimientoID, NombreComercial, DireccionReferencial, ZonaSector)
VALUES 
(1, 'MERCADO - Jr. Joaquin Bernal', 'Jr. Joaquin Bernal', 'Sector SJM'),
(2, 'TIENDA DE CONVENIENCIA - Av. Gillermo Billinghurst', 'Av. Gillermo Billinghurst', 'Sector SJM'),
(2, 'TIENDA DE CONVENIENCIA - Av. César Canevaro', 'Av. César Canevaro', 'Sector SJM'),
(3, 'RESTAURANT - Av. José Maria Seguin', 'Av. José Maria Seguin', 'Sector SJM'),
(3, 'RESTAURANT - Av. San Juan', 'Av. San Juan', 'Sector SJM'),
(4, 'CARWASH - Av. Vargas Machuca', 'Av. Vargas Machuca', 'Sector SJM'),
(2, 'TIENDA DE CONVENIENCIA - Av. Miguel Iglesias', 'Av. Miguel Iglesias', 'Sector SJM'),
(1, 'MERCADO - Av. Miguel Iglesias', 'Av. Miguel Iglesias', 'Sector SJM'),
(5, 'RECICLADORA - Av. Los Girasoles', 'Av. Los Girasoles', 'Sector SJM'),
(2, 'TIENDA DE CONVENIENCIA - Av. San Juan', 'Av. San Juan', 'Sector SJM'),
(4, 'CARWASH - Jr. Buenaventura Aguirre', 'Jr. Buenaventura Aguirre', 'Sector SJM'),
(3, 'RESTAURANT - Av. Ramón Vargas Machuca', 'Av. Ramón Vargas Machuca', 'Sector SJM'),
(5, 'RECICLADORA - A.A.H.H Villa Primavera', 'A.A.H.H Villa Primavera', 'Sector SJM'),
(3, 'RESTAURANT - Av. Los Héroes, Zona D', 'Av. Los Héroes, Zona D', 'Sector SJM'),
(3, 'RESTAURANT - Av. Salvador Allende junto a Av. Defensores de Lima', 'Av. Salvador Allende junto a Av. Defensores de Lima', 'Sector SJM'),
(2, 'TIENDA DE CONVENIENCIA - Av. Salvador Allende', 'Av. Salvador Allende', 'Sector SJM'),
(3, 'RESTAURANT - Av. César Canevaro', 'Av. César Canevaro', 'Sector SJM'),
(3, 'RESTAURANT - Av. El triunfo', 'Av. El triunfo', 'Sector SJM'),
(6, 'NEGOCIO COMERCIAL - Av. El triunfo', 'Av. El triunfo', 'Sector SJM'),
(4, 'CARWASH - Av. Lizardo Montero', 'Av. Lizardo Montero', 'Sector SJM'),
(6, 'NEGOCIO COMERCIAL - Av. Augusto Salazar Bondy', 'Av. Augusto Salazar Bondy', 'Sector SJM'),
(2, 'TIENDA DE CONVENIENCIA - Jr. Jesus Morales', 'Jr. Jesus Morales', 'Sector SJM'),
(2, 'TIENDA DE CONVENIENCIA - Av. Ramón Vargas Machuca', 'Av. Ramón Vargas Machuca', 'Sector SJM'),
(3, 'RESTAURANT - Jr. San Juan de Miraflores', 'Jr. San Juan de Miraflores', 'Sector SJM'),
(3, 'RESTAURANT - Jr. Libertadores', 'Jr. Libertadores', 'Sector SJM'),
(3, 'RESTAURANT - Av. Pachacutec', 'Av. Pachacutec', 'Sector SJM'),
(6, 'NEGOCIO COMERCIAL - Ctra. Panamericana Sur', 'Ctra. Panamericana Sur', 'Sector SJM'),
(4, 'CARWASH - Av. Victor Castro Iglesias', 'Av. Victor Castro Iglesias', 'Sector SJM'),
(3, 'RESTAURANT - Av. Los Lirios', 'Av. Los Lirios', 'Sector SJM');
GO

-- 6. GENERACIÓN MASIVA ULTRA RÁPIDA (100,000 REGISTROS DE ESTRÉS)
SET NOCOUNT ON;
BEGIN TRANSACTION;

WITH E1(N) AS (
    SELECT 1 FROM (VALUES (1),(1),(1),(1),(1),(1),(1),(1),(1),(1)) a(N)
), 
E2(N) AS (SELECT 1 FROM E1 a CROSS JOIN E1 b),
E4(N) AS (SELECT 1 FROM E2 a CROSS JOIN E2 b),
E6(N) AS (SELECT 1 FROM E4 a CROSS JOIN E2 b),
Tally(N) AS (SELECT ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) FROM E6)

INSERT INTO dbo.SUPERVISION_PLANEFA (
    NumeroActa, FechaSupervision, AnioFiscal, MesReportado, RUC_Entidad,
    EstablecimientoID, AspectoID, ModalidadID, InstrumentoID, ValorMedido,
    ObservacionesTecnicas, EstadoSupervision
)
SELECT
    CONCAT('ACTA-SIM-', RIGHT('000000' + CAST(N AS VARCHAR(10)), 7)) AS NumeroActa,
    DATEADD(MINUTE, (N % 525600),
        CASE WHEN N % 2 = 0 THEN CAST('2025-01-01' AS DATETIME2)
             ELSE CAST('2026-01-01' AS DATETIME2) END) AS FechaSupervision,
    CASE WHEN N % 2 = 0 THEN 2025 ELSE 2026 END AS AnioFiscal,
    CHOOSE(MONTH(DATEADD(MINUTE, N,
        CASE WHEN N % 2 = 0 THEN CONVERT(datetime2,'20250101')
             ELSE CONVERT(datetime2,'20260101') END)),
        'ENERO','FEBRERO','MARZO','ABRIL','MAYO','JUNIO','JULIO','AGOSTO',
        'SETIEMBRE','OCTUBRE','NOVIEMBRE','DICIEMBRE') AS MesReportado,
    '20131378204' AS RUC_Entidad,
    ((N % 29) + 1) AS EstablecimientoID,
    ((N % 4) + 1) AS AspectoID,
    CASE WHEN (N % 2 = 0) THEN 1 ELSE 2 END AS ModalidadID,
    CASE WHEN (N % 2 = 0) THEN NULL ELSE 1 END AS InstrumentoID,
    CASE WHEN (N % 2 = 0) THEN NULL ELSE CAST((60.00 + (N % 30) + ((N % 10) * 0.1)) AS DECIMAL(6,2)) END AS ValorMedido,
    'Carga masiva simulada para evaluación de rendimiento y monitoreo PLANEFA.' AS ObservacionesTecnicas,
    'EJECUTADA' AS EstadoSupervision
FROM Tally
WHERE N <= 100000;

COMMIT TRANSACTION;
SET NOCOUNT OFF;
GO

-- ----------------------------------------------------------------------------
-- 6.1 PARTICIONAMIENTO HORIZONTAL PARA REPORTES (SEMANA 12)
-- ----------------------------------------------------------------------------
-- Se crea una tabla de consulta particionada por FechaSupervision.
-- Particiones históricas y activas en filegroups separados.
CREATE PARTITION FUNCTION PF_Supervision_Fecha (DATETIME2(0))
AS RANGE RIGHT FOR VALUES
(
    '2025-01-01T00:00:00',
    '2026-01-01T00:00:00',
    '2027-01-01T00:00:00'
);
GO

CREATE PARTITION SCHEME PS_Supervision_Fecha
AS PARTITION PF_Supervision_Fecha
TO (FG_HIST, FG_HIST, FG_ACT, FG_ACT);
GO

-- Tabla espejo de consulta con índice clustered alineado a la partición.
CREATE TABLE dbo.SUPERVISION_PLANEFA_PARTICIONADA
(
    SupervisionID INT NOT NULL,
    FechaSupervision DATETIME2(0) NOT NULL,
    AnioFiscal SMALLINT NOT NULL,
    MesReportado VARCHAR(20) NOT NULL,
    RUC_Entidad CHAR(11) NOT NULL,
    EstablecimientoID INT NOT NULL,
    AspectoID INT NOT NULL,
    ModalidadID INT NOT NULL,
    InstrumentoID INT NULL,
    ValorMedido DECIMAL(6,2) NULL,
    EstadoSupervision VARCHAR(25) NOT NULL,
    CONSTRAINT PK_Supervision_Particionada
        PRIMARY KEY CLUSTERED (SupervisionID, FechaSupervision)
        ON PS_Supervision_Fecha(FechaSupervision)
)
ON PS_Supervision_Fecha(FechaSupervision);
GO

INSERT INTO dbo.SUPERVISION_PLANEFA_PARTICIONADA
(
    SupervisionID, FechaSupervision, AnioFiscal, MesReportado,
    RUC_Entidad, EstablecimientoID, AspectoID, ModalidadID,
    InstrumentoID, ValorMedido, EstadoSupervision
)
SELECT
    SupervisionID, FechaSupervision, AnioFiscal, MesReportado,
    RUC_Entidad, EstablecimientoID, AspectoID, ModalidadID,
    InstrumentoID, ValorMedido, EstadoSupervision
FROM dbo.SUPERVISION_PLANEFA;
GO

-- Comprobar la distribución de filas entre particiones.
SELECT
    $PARTITION.PF_Supervision_Fecha(FechaSupervision) AS NumeroParticion,
    COUNT_BIG(*) AS CantidadRegistros,
    MIN(FechaSupervision) AS FechaMinima,
    MAX(FechaSupervision) AS FechaMaxima
FROM dbo.SUPERVISION_PLANEFA_PARTICIONADA
GROUP BY $PARTITION.PF_Supervision_Fecha(FechaSupervision)
ORDER BY NumeroParticion;
GO

-- ----------------------------------------------------------------------------
-- ESCALABILIDAD: ALCANCE DOCUMENTADO (SEMANA 12)
-- ----------------------------------------------------------------------------
-- Vertical: aumentar CPU, RAM y almacenamiento del servidor SQL Server.
-- Horizontal: distribuir lecturas/reportes entre servidores o réplicas.
-- Replicación: este proyecto deja identificada la tabla publicadora y la
-- tabla destino; activar replicación transaccional requiere configurar
-- Distributor, Publisher, Subscriber, agentes y permisos en el entorno.
-- No se activa automáticamente porque depende de la infraestructura local.
GO

-- Actualizar estadísticas de la base de datos tras la carga masiva
UPDATE STATISTICS dbo.SUPERVISION_PLANEFA WITH FULLSCAN;
GO
