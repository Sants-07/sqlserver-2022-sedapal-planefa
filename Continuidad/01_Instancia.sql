USE master;
SELECT @@SERVERNAME AS Instancia,
       SERVERPROPERTY('ProductVersion') AS VersionMotor,
       SERVERPROPERTY('Edition') AS Edicion,
       SERVERPROPERTY('InstanceDefaultBackupPath') AS RutaBackupServidor,
       SERVERPROPERTY('IsHadrEnabled') AS AlwaysOnHabilitado;
SELECT servicename,status_desc,startup_type_desc,service_account
FROM sys.dm_server_services;
SELECT name,recovery_model_desc,log_reuse_wait_desc,user_access_desc
FROM sys.databases WHERE name IN ('SEDAPAL_EC3','PLANEFA_SJM_EC3','EC3_PITR_Origen');
SELECT session_id, net_transport, auth_scheme, encrypt_option
FROM sys.dm_exec_connections WHERE session_id=@@SPID;
