:ON ERROR EXIT
USE SEDAPAL_EC3;
GO
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;
GO

-- Semanas 1-4. Motor, memoria efectiva, archivos y permisos.
SELECT @@VERSION AS Motor, SERVERPROPERTY('Edition') AS Edicion,
       SERVERPROPERTY('IsHadrEnabled') AS AlwaysOnHabilitado;
SELECT name, value_in_use FROM sys.configurations
WHERE name IN ('min server memory (MB)', 'max server memory (MB)', 'max degree of parallelism');
SELECT fg.name AS Filegroup, f.name, f.type_desc, f.size/128.0 AS MB
FROM sys.database_files f LEFT JOIN sys.filegroups fg ON f.data_space_id=fg.data_space_id;
SELECT USER_NAME(role_principal_id) Rol, USER_NAME(member_principal_id) Miembro
FROM sys.database_role_members WHERE role_principal_id IN
    (SELECT principal_id FROM sys.database_principals WHERE name LIKE 'rol[_]%');
-- Semana 5. CTE, JOIN, agregación y funciones de ventana.
WITH Totales AS (
 SELECT PlantaID, SUM(VolumenM3) AS VolumenM3 FROM dbo.ProduccionAnalitica
 WHERE Estado='VALIDADO' AND Fecha >= '20260101' AND Fecha < '20270101' GROUP BY PlantaID
)
SELECT p.Nombre, t.VolumenM3, DENSE_RANK() OVER(ORDER BY t.VolumenM3 DESC) AS Ranking,
       CAST(100.0*t.VolumenM3 / NULLIF(SUM(t.VolumenM3) OVER(),0) AS decimal(8,2)) AS ParticipacionPct
FROM Totales t JOIN dbo.Planta p ON p.PlantaID=t.PlantaID;
SELECT * FROM dbo.fn_ResumenProduccion('20260101','20270101');
GO
-- Semanas 6-8. Alta, bitácora y rechazo de datos inválidos. Prueba reversible.
BEGIN TRY
    BEGIN TRAN;
    EXEC dbo.usp_RegistrarProduccion 1, '20301231', 96, 99.25;
    IF NOT EXISTS (SELECT 1 FROM dbo.Produccion p JOIN dbo.AuditoriaProduccion a
        ON a.ProduccionID=p.ProduccionID WHERE p.Fecha='20301231' AND a.Accion='I')
        THROW 51001, N'No se verificó el registro auditado.', 1;
    SELECT a.* FROM dbo.AuditoriaProduccion a JOIN dbo.Produccion p
        ON p.ProduccionID=a.ProduccionID WHERE p.Fecha='20301231';
    ROLLBACK;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
END CATCH;
BEGIN TRY
    EXEC dbo.usp_RegistrarProduccion 1, '20301231', 96, -1.00;
    THROW 51002, N'Falló el control de volumen negativo.', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>547 THROW;
    SELECT ERROR_NUMBER() AS ErrorEsperado, XACT_STATE() AS TransaccionTrasRollback;
END CATCH;
GO
-- Semanas 4 y 15. RLS y máscara como operador real de laboratorio.
EXECUTE AS USER = 'operador_atarjea';
BEGIN TRY
    SELECT DISTINCT PlantaID AS PlantasVisibles FROM dbo.Produccion;
    SELECT Codigo, Contacto AS ContactoEnmascarado FROM dbo.Planta;
    IF EXISTS (SELECT 1 FROM dbo.Produccion WHERE PlantaID<>1)
        THROW 51003, N'RLS dejó pasar otra planta.', 1;
    BEGIN TRY
        EXEC dbo.usp_RegistrarProduccion 2, '20301231', 96, 1.00;
        THROW 51004, N'RLS no bloqueó la escritura.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()<>33504 THROW;
        SELECT ERROR_NUMBER() AS BloqueoRLS;
    END CATCH;
    REVERT;
END TRY
BEGIN CATCH
    REVERT;
    THROW;
END CATCH;
GO
-- Semanas 9-10. Activar plan real (Ctrl+M). Comparar Mensajes y filas.
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.Produccion')
              AND name='IX_Produccion_EstadoFecha')
    CREATE INDEX IX_Produccion_EstadoFecha ON dbo.Produccion(Estado,Fecha,PlantaID)
        INCLUDE (Turno,VolumenM3);
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
SELECT PlantaID, Fecha, Turno, VolumenM3 FROM dbo.Produccion
WITH (INDEX(PK_Produccion))
WHERE Estado='VALIDADO' AND Fecha='20260115' AND PlantaID=1 OPTION(RECOMPILE);
SELECT PlantaID, Fecha, Turno, VolumenM3 FROM dbo.Produccion
WITH (INDEX(IX_Produccion_EstadoFecha))
WHERE Estado='VALIDADO' AND Fecha='20260115' AND PlantaID=1 OPTION(RECOMPILE);
SELECT PlantaID, Fecha, Cantidad FROM dbo.v_ConteoDiario WITH (NOEXPAND)
WHERE PlantaID=1 AND Fecha='20260115';
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO
-- Consulta independiente para Query Store. Promedio ponderado por ejecuciones.
SELECT COUNT_BIG(*) AS TotalMonitoreado FROM dbo.ProduccionAnalitica WHERE Fecha='20260115';
EXEC sys.sp_query_store_flush_db;
SELECT actual_state_desc, query_capture_mode_desc FROM sys.database_query_store_options;
SELECT TOP (10) q.query_id,p.plan_id,SUM(r.count_executions) Ejecuciones,
    SUM(r.avg_duration*r.count_executions)/NULLIF(SUM(r.count_executions),0)/1000.0 AS Duracion_ms,
    SUM(r.avg_logical_io_reads*r.count_executions)/NULLIF(SUM(r.count_executions),0) AS Lecturas,
    LEFT(t.query_sql_text,160) AS Texto
FROM sys.query_store_query q JOIN sys.query_store_query_text t ON t.query_text_id=q.query_text_id
JOIN sys.query_store_plan p ON p.query_id=q.query_id
JOIN sys.query_store_runtime_stats r ON r.plan_id=p.plan_id
WHERE r.execution_type=0 AND t.query_sql_text LIKE '%TotalMonitoreado%'
GROUP BY q.query_id,p.plan_id,t.query_sql_text ORDER BY Duracion_ms DESC;
SELECT session_id, blocking_session_id, wait_type FROM sys.dm_exec_requests WHERE database_id=DB_ID();
GO
-- Semana 12. Refrescar y comprimir incluso grupos pequeños de la carga de prueba.
EXEC dbo.usp_RefrescarAnalitica;
ALTER INDEX CCI_ProduccionAnalitica ON dbo.ProduccionAnalitica
REORGANIZE WITH (COMPRESS_ALL_ROW_GROUPS = ON);
SELECT OBJECT_NAME(object_id) AS Objeto,name,type_desc
FROM sys.indexes
WHERE object_id IN (OBJECT_ID('dbo.Produccion'),OBJECT_ID('dbo.ProduccionAnalitica'),
                    OBJECT_ID('dbo.v_ConteoDiario')) AND index_id>0;
SELECT partition_number,state_description,total_rows FROM sys.column_store_row_groups
WHERE object_id=OBJECT_ID('dbo.ProduccionAnalitica');
-- El plan real del conteo de 2026 muestra la partición leída.
SELECT $PARTITION.PF_ProduccionFecha(Fecha) AS Particion, COUNT_BIG(*) AS Filas
FROM dbo.ProduccionAnalitica GROUP BY $PARTITION.PF_ProduccionFecha(Fecha);
SELECT COUNT_BIG(*) AS Filas2026 FROM dbo.ProduccionAnalitica
WHERE Fecha>='20260101' AND Fecha<'20270101';
-- Calidad y reconciliación de conjuntos. Esperado: 0 en ambos controles tras refrescar.
SELECT COUNT_BIG(*) AS FilasFaltantesOConDiferencias FROM (
    SELECT ProduccionID,PlantaID,Fecha,Turno,VolumenM3,Estado FROM dbo.Produccion
    EXCEPT
    SELECT ProduccionID,PlantaID,Fecha,Turno,VolumenM3,Estado FROM dbo.ProduccionAnalitica
) d;
SELECT COUNT_BIG(*) AS FilasDeMas FROM (
    SELECT ProduccionID,PlantaID,Fecha,Turno,VolumenM3,Estado FROM dbo.ProduccionAnalitica
    EXCEPT
    SELECT ProduccionID,PlantaID,Fecha,Turno,VolumenM3,Estado FROM dbo.Produccion
) d;
GO
