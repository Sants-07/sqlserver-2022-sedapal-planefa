# Gestión de datos de producción en SQL Server 2022 (SEDAPAL y PLANEFA)

Trabajo integrador de la universidad (curso Sistema de Gestión de Base de Datos, 2026-2), desarrollado en equipo con **SQL Server 2022** y **SQL Server Management Studio (SSMS)**.

Modela el registro, la auditoría y el análisis de producción de agua por planta, con una segunda variante de fiscalización ambiental (PLANEFA). **Todos los datos son sintéticos** (cargas de prueba generadas por los scripts).

## Qué demuestra

| Tema | Qué se hizo |
|---|---|
| Diseño relacional | Tablas con claves primarias/foráneas, restricciones `CHECK` y `UNIQUE` |
| T-SQL | CTE, `JOIN`, agregaciones, funciones de ventana (`DENSE_RANK`), `EXCEPT` para cuadrar tablas |
| Programación | Procedimientos almacenados con transacciones, `TRY/CATCH` y `THROW`; triggers de auditoría |
| Rendimiento | Índices cubrientes y filtrados, Query Store, comparación de I/O con y sin índice |
| Escalabilidad | Particionamiento por fecha y columnstore |
| Concurrencia | RCSI, SNAPSHOT, interbloqueos y Extended Events |
| Seguridad | Roles, Row-Level Security (RLS), enmascarado de datos, SQL Server Audit |
| Continuidad | Backups del log con SQL Server Agent y restauración a un punto en el tiempo (PITR) |
| Integración | Script en Python (`pyodbc`) que registra producción llamando a un procedimiento almacenado |

## Estructura

```
SEDAPAL/        Instalación de la base y validación semana a semana
PLANEFA/        Variante de fiscalización ambiental y consultas de rendimiento
Continuidad/    Concurrencia, Agent, PITR, auditoría y TDE (opcional)
Integracion/    registrar_produccion.py y guía de conexión por ODBC
EMPEZAR_AQUI.txt  Orden de ejecución en SSMS
```

## Cómo ejecutarlo

1. Instalar SQL Server 2022 (Developer) y SSMS.
2. Seguir el orden de `EMPEZAR_AQUI.txt` (varios scripts requieren activar *Query > SQLCMD Mode*).
3. Para la parte de Python: `pip install pyodbc`, instalar Microsoft ODBC Driver 18 y definir la variable `EC3_SQL_ODBC` como se explica en `Integracion/LEEME.txt`.

> Los scripts crean bases de laboratorio. No los ejecutes en un servidor con datos reales.

## Ejemplo de consulta (ranking de producción por planta)

```sql
WITH Totales AS (
  SELECT PlantaID, SUM(VolumenM3) AS VolumenM3
  FROM dbo.ProduccionAnalitica
  WHERE Estado = 'VALIDADO' AND Fecha >= '20260101' AND Fecha < '20270101'
  GROUP BY PlantaID
)
SELECT p.Nombre, t.VolumenM3,
       DENSE_RANK() OVER (ORDER BY t.VolumenM3 DESC) AS Ranking,
       CAST(100.0 * t.VolumenM3 / NULLIF(SUM(t.VolumenM3) OVER (), 0) AS decimal(8,2)) AS ParticipacionPct
FROM Totales t
JOIN dbo.Planta p ON p.PlantaID = t.PlantaID;
```

## Autores

- Santiago Caycho ([@Sants-07](https://github.com/Sants-07))
- [Nombre de tu compañero/a]

## Nota

SEDAPAL se usa solo como caso de estudio académico; no hay relación con la empresa ni se usan sus datos reales.
