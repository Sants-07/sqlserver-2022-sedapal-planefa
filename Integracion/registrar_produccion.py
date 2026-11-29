"""Ejemplo SEDAPAL. Requiere pyodbc y Microsoft ODBC Driver 18."""
import argparse
import os
from datetime import date
from decimal import Decimal

import pyodbc


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("fecha", type=date.fromisoformat)
    parser.add_argument("turno", type=int, choices=range(1, 97), metavar="1-96")
    parser.add_argument("volumen", type=Decimal)
    parser.add_argument("--planta", type=int, default=1)
    args = parser.parse_args()
    if not args.volumen.is_finite() or not Decimal("0") <= args.volumen <= Decimal("999999999999.99"):
        parser.error("El volumen debe estar dentro del rango decimal(14,2) y ser no negativo.")
    if args.volumen.as_tuple().exponent < -2:
        parser.error("Use un máximo de dos decimales.")
    connection_string = os.environ.get("EC3_SQL_ODBC")
    if not connection_string:
        parser.error("Defina EC3_SQL_ODBC según Integracion/LEEME.txt.")
    connection = pyodbc.connect(connection_string, autocommit=True)
    try:
        with connection.cursor() as cursor:
            cursor.execute(
                "EXEC dbo.usp_RegistrarProduccion @PlantaID=?, @Fecha=?, @Turno=?, @VolumenM3=?",
                args.planta, args.fecha, args.turno, args.volumen,
            )
        print("Producción registrada como PENDIENTE.")
    finally:
        connection.close()


if __name__ == "__main__":
    main()
