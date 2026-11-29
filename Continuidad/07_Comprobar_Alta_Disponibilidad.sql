-- Consultas de evidencia en ambos nodos con permisos de monitoreo.
USE master;
SELECT @@SERVERNAME AS Nodo, SERVERPROPERTY('IsHadrEnabled') AS AlwaysOnHabilitado;
IF CONVERT(int,SERVERPROPERTY('IsHadrEnabled'))=1
BEGIN
    SELECT ag.name,ar.replica_server_name,ar.availability_mode_desc,ar.failover_mode_desc,
           rs.role_desc,rs.connected_state_desc
    FROM sys.availability_groups ag JOIN sys.availability_replicas ar ON ag.group_id=ar.group_id
    LEFT JOIN sys.dm_hadr_availability_replica_states rs ON ar.replica_id=rs.replica_id;
    SELECT DB_NAME(database_id) AS BaseLocal, is_local,synchronization_state_desc,
           synchronization_health_desc,log_send_queue_size,redo_queue_size,last_commit_time
    FROM sys.dm_hadr_database_replica_states;
END;
SELECT name,is_published,is_subscribed FROM sys.databases WHERE name IN(N'SEDAPAL_EC3',N'PLANEFA_SJM_EC3');
