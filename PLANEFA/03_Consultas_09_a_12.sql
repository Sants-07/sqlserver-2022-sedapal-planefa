-- VERIFICACION RESUMIDA - PLANEFA SJM (SEMANAS 9 A 12)
USE PLANEFA_SJM_EC3;
GO
SET NOCOUNT ON;
GO

-- ============================================================
-- SEMANA 9: QUERY STORE Y PLANES DE EJECUCION
-- ============================================================

-- 9.1 Estado de Query Store (debe ser READ_WRITE)
SELECT actual_state_desc AS EstadoActual,
       desired_state_desc AS EstadoDeseado,
       current_storage_size_mb AS UsoMB
FROM sys.database_query_store_options;
GO

-- 9.2 Generar carga y volcar datos a Query Store
SELECT COUNT(*) FROM dbo.SUPERVISION_PLANEFA
WHERE EstadoSupervision = 'EJECUTADA' AND AnioFiscal = 2026 AND MesReportado = 'ENERO';

SELECT TOP (50) NumeroActa, MesReportado, ValorMedido
FROM dbo.SUPERVISION_PLANEFA WHERE ModalidadID = 2 ORDER BY ValorMedido DESC;

SELECT TE.NombreTipo, COUNT(*) AS Total
FROM dbo.SUPERVISION_PLANEFA S
JOIN dbo.ESTABLECIMIENTO E ON E.EstablecimientoID = S.EstablecimientoID
JOIN dbo.TIPO_ESTABLECIMIENTO TE ON TE.TipoEstablecimientoID = E.TipoEstablecimientoID
GROUP BY TE.NombreTipo;
GO
EXEC sys.sp_query_store_flush_db;
GO

-- 9.3 Plan real + I/O (activar Ctrl+M): con indice vs escaneo forzado
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
PRINT '--- CON INDICE ---';
SELECT NumeroActa, FechaSupervision, ValorMedido
FROM dbo.SUPERVISION_PLANEFA
WHERE EstadoSupervision = 'EJECUTADA' AND AnioFiscal = 2025 AND MesReportado = 'ENERO';

SET STATISTICS IO ON;
SET STATISTICS TIME ON;
PRINT '--- SIN INDICE (escaneo forzado) ---';
SELECT NumeroActa, FechaSupervision, ValorMedido
FROM dbo.SUPERVISION_PLANEFA WITH (INDEX(0))
WHERE EstadoSupervision = 'EJECUTADA' AND AnioFiscal = 2025 AND MesReportado = 'ENERO';

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

-- 9.4 Top 5 consultas por duracion (Query Store)
SELECT TOP (5)
    Q.query_id, P.plan_id,
    SUM(RS.count_executions) AS Ejecuciones,
    CAST(SUM(RS.avg_duration * RS.count_executions) / NULLIF(SUM(RS.count_executions),0) / 1000.0 AS DECIMAL(18,2)) AS DuracionProm_ms,
    CAST(SUM(RS.avg_logical_io_reads * RS.count_executions) / NULLIF(SUM(RS.count_executions),0) AS DECIMAL(18,2)) AS LecturasLogicas,
    LEFT(QT.query_sql_text, 100) AS Consulta
FROM sys.query_store_query Q
JOIN sys.query_store_query_text QT ON QT.query_text_id = Q.query_text_id
JOIN sys.query_store_plan P ON P.query_id = Q.query_id
JOIN sys.query_store_runtime_stats RS ON RS.plan_id = P.plan_id
WHERE QT.query_sql_text LIKE '%SUPERVISION_PLANEFA%'
  AND QT.query_sql_text NOT LIKE '%query_store%'
GROUP BY Q.query_id, P.plan_id, QT.query_sql_text
ORDER BY DuracionProm_ms DESC;
GO

-- ============================================================
-- SEMANA 10: INDEXACION AVANZADA
-- ============================================================

-- 10.1 Todos los indices con columnas clave, INCLUDE y filtro
SELECT
    OBJECT_NAME(I.object_id) AS Tabla,
    I.name AS Indice,
    I.type_desc AS Tipo,
    I.is_unique AS EsUnico,
    ISNULL(STUFF((SELECT ', ' + C.name
                  FROM sys.index_columns IC
                  JOIN sys.columns C ON C.object_id = IC.object_id AND C.column_id = IC.column_id
                  WHERE IC.object_id = I.object_id AND IC.index_id = I.index_id AND IC.is_included_column = 0
                  ORDER BY IC.key_ordinal
                  FOR XML PATH(''), TYPE).value('.', 'NVARCHAR(MAX)'), 1, 2, ''), '') AS ColumnasClave,
    ISNULL(STUFF((SELECT ', ' + C.name
                  FROM sys.index_columns IC
                  JOIN sys.columns C ON C.object_id = IC.object_id AND C.column_id = IC.column_id
                  WHERE IC.object_id = I.object_id AND IC.index_id = I.index_id AND IC.is_included_column = 1
                  ORDER BY C.column_id
                  FOR XML PATH(''), TYPE).value('.', 'NVARCHAR(MAX)'), 1, 2, ''), '') AS ColumnasInclude,
    I.filter_definition AS Filtro
FROM sys.indexes I
JOIN sys.tables T ON T.object_id = I.object_id
WHERE I.index_id > 0
ORDER BY Tabla, I.index_id;
GO

-- 10.2 Uso de cada indice (ejecutar despues de las consultas de 9.2 y 9.3)
SELECT
    OBJECT_NAME(I.object_id) AS Tabla,
    I.name AS Indice,
    ISNULL(U.user_seeks, 0) AS Seeks,
    ISNULL(U.user_scans, 0) AS Scans,
    ISNULL(U.user_lookups, 0) AS Lookups,
    ISNULL(U.user_updates, 0) AS Updates
FROM sys.indexes I
LEFT JOIN sys.dm_db_index_usage_stats U
    ON U.object_id = I.object_id AND U.index_id = I.index_id AND U.database_id = DB_ID()
WHERE I.object_id IN (OBJECT_ID('dbo.SUPERVISION_PLANEFA'), OBJECT_ID('dbo.ESTABLECIMIENTO'))
  AND I.index_id > 0
ORDER BY Tabla, Indice;
GO

-- 10.3 Fragmentacion y accion recomendada
SELECT
    I.name AS Indice,
    CAST(IPS.avg_fragmentation_in_percent AS DECIMAL(6,2)) AS FragmentacionPct,
    IPS.page_count AS Paginas,
    CASE WHEN IPS.avg_fragmentation_in_percent >= 30 THEN 'REBUILD'
         WHEN IPS.avg_fragmentation_in_percent >= 5  THEN 'REORGANIZE'
         ELSE 'OK' END AS Recomendacion
FROM sys.dm_db_index_physical_stats(DB_ID(), OBJECT_ID('dbo.SUPERVISION_PLANEFA'), NULL, NULL, 'LIMITED') IPS
JOIN sys.indexes I ON I.object_id = IPS.object_id AND I.index_id = IPS.index_id
ORDER BY IPS.avg_fragmentation_in_percent DESC;
GO

-- ============================================================
-- SEMANA 11: CONCURRENCIA Y AISLAMIENTO
-- ============================================================

-- 11.1 Configuracion de aislamiento
SELECT name AS BaseDatos,
       is_read_committed_snapshot_on AS RCSI,
       snapshot_isolation_state_desc AS Snapshot
FROM sys.databases WHERE name = DB_NAME();
GO

-- 11.2 Prueba de niveles de aislamiento
SET TRANSACTION ISOLATION LEVEL SNAPSHOT;
BEGIN TRAN;
    SELECT COUNT(*) AS Total_Snapshot FROM dbo.SUPERVISION_PLANEFA;
COMMIT;

SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
BEGIN TRAN;
    SELECT COUNT(*) AS Total_Serializable FROM dbo.SUPERVISION_PLANEFA WHERE SupervisionID <= 100;
    SELECT resource_type, request_mode, COUNT(*) AS Cantidad
    FROM sys.dm_tran_locks
    WHERE request_session_id = @@SPID AND resource_database_id = DB_ID()
    GROUP BY resource_type, request_mode;
COMMIT;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
GO

-- 11.3 Bloqueos en espera (vacio = sin bloqueos)
SELECT session_id, blocking_session_id, wait_type, wait_time
FROM sys.dm_exec_requests
WHERE database_id = DB_ID() AND blocking_session_id <> 0;
GO

-- 11.4 Sesion de Extended Events (debe decir EN EJECUCION)
SELECT S.name AS Sesion,
       CASE WHEN RS.name IS NULL THEN 'DETENIDA' ELSE 'EN EJECUCION' END AS Estado
FROM sys.server_event_sessions S
LEFT JOIN sys.dm_xe_sessions RS ON RS.name = S.name
WHERE S.name = 'EC3_Deadlocks';
GO

-- ============================================================
-- SEMANA 12: ESCALABILIDAD Y PARTICIONAMIENTO
-- ============================================================

-- 12.1 Filas por particion
SELECT
    $PARTITION.PF_Supervision_Fecha(FechaSupervision) AS NumeroParticion,
    COUNT_BIG(*) AS CantidadRegistros,
    MIN(FechaSupervision) AS FechaMinima,
    MAX(FechaSupervision) AS FechaMaxima
FROM dbo.SUPERVISION_PLANEFA_PARTICIONADA
GROUP BY $PARTITION.PF_Supervision_Fecha(FechaSupervision)
ORDER BY NumeroParticion;
GO

-- 12.2 Eliminacion de particiones (Ctrl+M: debe leer 1 sola particion)
SET STATISTICS IO ON;

PRINT '--- Tabla normal ---';
SELECT COUNT(*) AS Total FROM dbo.SUPERVISION_PLANEFA
WHERE FechaSupervision >= '2026-01-01' AND FechaSupervision < '2027-01-01';

PRINT '--- Tabla particionada ---';
SELECT COUNT(*) AS Total FROM dbo.SUPERVISION_PLANEFA_PARTICIONADA
WHERE FechaSupervision >= '2026-01-01' AND FechaSupervision < '2027-01-01';

SET STATISTICS IO OFF;
GO

-- 12.3 Replicacion (0 = documentada, no activada) y recursos del servidor
SELECT name AS BaseDatos, is_published AS EsPublicadora, is_subscribed AS EsSuscriptora
FROM sys.databases WHERE name = DB_NAME();

SELECT cpu_count AS CPUs,
       CAST(physical_memory_kb / 1024.0 / 1024 AS DECIMAL(8,2)) AS RAM_GB
FROM sys.dm_os_sys_info;
GO

-- ============================================================
-- RESUMEN FINAL: CUMPLE / REVISAR
-- ============================================================
SELECT Semana, Requisito, Resultado
FROM (VALUES
 (9,  'Query Store activo (READ_WRITE)',
      (SELECT CASE WHEN actual_state_desc = 'READ_WRITE' THEN 'CUMPLE' ELSE 'REVISAR' END FROM sys.database_query_store_options)),
 (9,  'Query Store con consultas registradas',
      CASE WHEN (SELECT COUNT(*) FROM sys.query_store_query) > 0 THEN 'CUMPLE' ELSE 'REVISAR' END),
 (10, '4 o mas indices no clustered en SUPERVISION_PLANEFA',
      CASE WHEN (SELECT COUNT(*) FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.SUPERVISION_PLANEFA') AND type_desc = 'NONCLUSTERED') >= 4 THEN 'CUMPLE' ELSE 'REVISAR' END),
 (10, 'Indice filtrado existente',
      CASE WHEN EXISTS (SELECT 1 FROM sys.indexes WHERE has_filter = 1) THEN 'CUMPLE' ELSE 'REVISAR' END),
 (10, 'Indices cubrientes (INCLUDE)',
      CASE WHEN EXISTS (SELECT 1 FROM sys.index_columns WHERE is_included_column = 1) THEN 'CUMPLE' ELSE 'REVISAR' END),
 (11, 'RCSI y SNAPSHOT activos',
      CASE WHEN (SELECT is_read_committed_snapshot_on FROM sys.databases WHERE name = DB_NAME()) = 1
            AND (SELECT snapshot_isolation_state FROM sys.databases WHERE name = DB_NAME()) = 1 THEN 'CUMPLE' ELSE 'REVISAR' END),
 (11, 'Extended Events de deadlocks en ejecucion',
      CASE WHEN EXISTS (SELECT 1 FROM sys.dm_xe_sessions WHERE name = 'EC3_Deadlocks') THEN 'CUMPLE' ELSE 'REVISAR' END),
 (12, 'Funcion y esquema de particion creados',
      CASE WHEN EXISTS (SELECT 1 FROM sys.partition_functions WHERE name = 'PF_Supervision_Fecha')
            AND EXISTS (SELECT 1 FROM sys.partition_schemes WHERE name = 'PS_Supervision_Fecha') THEN 'CUMPLE' ELSE 'REVISAR' END),
 (12, 'Tabla particionada = original (100,000 filas)',
      CASE WHEN (SELECT COUNT_BIG(*) FROM dbo.SUPERVISION_PLANEFA) = 100000
            AND (SELECT COUNT_BIG(*) FROM dbo.SUPERVISION_PLANEFA_PARTICIONADA) = 100000 THEN 'CUMPLE' ELSE 'REVISAR' END)
) AS R(Semana, Requisito, Resultado)
ORDER BY Semana;
GO
