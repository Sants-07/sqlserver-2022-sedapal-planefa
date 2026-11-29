:ON ERROR EXIT
-- Ejecutar una vez completa. Cambiar USE para usar el caso PLANEFA.
USE SEDAPAL_EC3;
GO
IF OBJECT_ID('dbo.EC3_Concurrencia','U') IS NULL
BEGIN
    CREATE TABLE dbo.EC3_Concurrencia(Id int PRIMARY KEY, Valor int NOT NULL);
    INSERT dbo.EC3_Concurrencia VALUES(1,10),(2,20);
END;
IF NOT EXISTS(SELECT 1 FROM sys.server_event_sessions WHERE name=N'EC3_Deadlocks')
    EXEC(N'CREATE EVENT SESSION EC3_Deadlocks ON SERVER
           ADD EVENT sqlserver.xml_deadlock_report
           ADD TARGET package0.ring_buffer(SET max_memory=2048)');
IF NOT EXISTS(SELECT 1 FROM sys.dm_xe_sessions WHERE name=N'EC3_Deadlocks')
    ALTER EVENT SESSION EC3_Deadlocks ON SERVER STATE=START;
GO
/* Abrir dos ventanas en la misma base. Copiar el bloque A y luego B (antes de 8 segundos).
A
SET DEADLOCK_PRIORITY NORMAL;
BEGIN TRY
    BEGIN TRAN;
    UPDATE dbo.EC3_Concurrencia SET Valor+=1 WHERE Id=1;
    WAITFOR DELAY '00:00:08';
    UPDATE dbo.EC3_Concurrencia SET Valor+=1 WHERE Id=2;
    ROLLBACK;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
END CATCH;
B
SET DEADLOCK_PRIORITY LOW;
BEGIN TRY
    BEGIN TRAN;
    UPDATE dbo.EC3_Concurrencia SET Valor+=1 WHERE Id=2;
    WAITFOR DELAY '00:00:08';
    UPDATE dbo.EC3_Concurrencia SET Valor+=1 WHERE Id=1;
    ROLLBACK;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    SET DEADLOCK_PRIORITY NORMAL;
    THROW;
END CATCH;
SET DEADLOCK_PRIORITY NORMAL;

Prueba de aislamiento (otra ronda, sin A/B de arriba):
1. A: BEGIN TRAN; UPDATE dbo.EC3_Concurrencia SET Valor+=100 WHERE Id=1;
2. B: SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
      SELECT * FROM dbo.EC3_Concurrencia WHERE Id=1; -- RCSI: ve 10 sin esperar.
      SET LOCK_TIMEOUT 2000;
      SELECT * FROM dbo.EC3_Concurrencia WITH (READCOMMITTEDLOCK) WHERE Id=1; -- 1222
      SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;
      SELECT * FROM dbo.EC3_Concurrencia WHERE Id=1; -- 1222; lecturas por bloqueos.
      SET TRANSACTION ISOLATION LEVEL SNAPSHOT;
      BEGIN TRAN;
      SELECT * FROM dbo.EC3_Concurrencia WHERE Id=1; -- 10.
3. A: COMMIT; -- publica 110.
4. B: SELECT * FROM dbo.EC3_Concurrencia WHERE Id=1; -- conserva 10.
      COMMIT; SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
      SET LOCK_TIMEOUT -1;
      SELECT * FROM dbo.EC3_Concurrencia WHERE Id=1; -- 110.
5. A: UPDATE dbo.EC3_Concurrencia SET Valor=10 WHERE Id=1;
Captura: ejecutar de nuevo solo el SELECT inferior después del cruce.
*/
SELECT e.value('@timestamp','nvarchar(40)') AS FechaUTC, e.query('.') AS EventoDeadlock
FROM (
    SELECT TRY_CAST(t.target_data AS xml) AS datos
    FROM sys.dm_xe_session_targets t JOIN sys.dm_xe_sessions s ON t.event_session_address=s.address
    WHERE s.name=N'EC3_Deadlocks' AND t.target_name=N'ring_buffer'
) x CROSS APPLY x.datos.nodes('/RingBufferTarget/event[@name="xml_deadlock_report"]') q(e)
ORDER BY FechaUTC DESC;
GO
