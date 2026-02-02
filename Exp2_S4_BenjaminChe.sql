-- Benjamin Che

-- =====================================================================
-- CASO 1: PUNTOS CÍRCULO ALL THE BEST
-- =====================================================================

VARIABLE b_tramo1_inf NUMBER;
VARIABLE b_tramo1_sup NUMBER;
VARIABLE b_tramo2_inf NUMBER;
VARIABLE b_tramo2_sup NUMBER;
VARIABLE b_tramo3_inf NUMBER;

EXEC :b_tramo1_inf := 500000;
EXEC :b_tramo1_sup := 700000;
EXEC :b_tramo2_inf := 700001;
EXEC :b_tramo2_sup := 900000;
EXEC :b_tramo3_inf := 900001;

SET SERVEROUTPUT ON;

DECLARE
    -- cursores
    -- principal: obtiene meses/años distintos que tienen transacciones en el año anterior
    TYPE t_cursor_resumen IS REF CURSOR;
    cur_meses_anno  t_cursor_resumen;

    -- secundario con parámetro: obtiene el detalle de transacciones para un mes/año dado
    CURSOR cur_transacciones(p_mes_anno VARCHAR2) IS
        SELECT  c.numrun
               ,c.dvrun
               ,tc.nro_tarjeta
               ,t.nro_transaccion
               ,t.fecha_transaccion
               ,tt.nombre_tptran_tarjeta   AS tipo_transaccion
               ,t.monto_transaccion
               ,c.cod_tipo_cliente
        FROM    transaccion_tarjeta_cliente t
                JOIN tarjeta_cliente tc      ON t.nro_tarjeta = tc.nro_tarjeta
                JOIN cliente c               ON tc.numrun = c.numrun
                JOIN tipo_transaccion_tarjeta tt ON t.cod_tptran_tarjeta = tt.cod_tptran_tarjeta
        WHERE   TO_CHAR(t.fecha_transaccion, 'MMYYYY') = p_mes_anno
        ORDER BY t.fecha_transaccion ASC
                ,c.numrun ASC
                ,t.nro_transaccion ASC;

    -- Tipos de dato
    TYPE t_array_puntos IS VARRAY(4) OF NUMBER;

    -- Registro PL/SQL para construir la fila de detalle
    reg_detalle     detalle_puntos_tarjeta_catb%ROWTYPE;

    -- Variables de proceso
    v_mes_anno              VARCHAR2(6);            -- mes/año actual del loop
    v_puntos                t_array_puntos;         -- VARRAY con valores de puntos
    v_puntos_calc           NUMBER;                 -- puntos calculados por transacción
    v_monto_anual           NUMBER;                 -- monto total anual del cliente
    v_cant_proc             NUMBER := 0;            -- cantidad de registros detalle procesados

    -- totalizadores mensuales para el resumen
    v_monto_compras         NUMBER;
    v_puntos_compras        NUMBER;
    v_monto_avances         NUMBER;
    v_puntos_avances        NUMBER;
    v_monto_savances        NUMBER;
    v_puntos_savances       NUMBER;

BEGIN
    -- PREPROCESO
    -- (1) puntos base, (2) extra tramo1, (3) extra tramo2, (4) extra tramo3
    v_puntos := t_array_puntos(250, 300, 550, 700);

    -- TRUNCAR TABLAS de destino para permitir ejecuciones repetidas
    EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_PUNTOS_TARJETA_CATB';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_PUNTOS_TARJETA_CATB';

    -- Abrir Variable de Cursor: obtiene los meses/años del año anterior que tienen transacciones
    OPEN cur_meses_anno FOR
        SELECT DISTINCT TO_CHAR(fecha_transaccion, 'MMYYYY') AS mes_anno
        FROM   transaccion_tarjeta_cliente
        WHERE  EXTRACT(YEAR FROM fecha_transaccion) = EXTRACT(YEAR FROM SYSDATE) - 1
        ORDER BY 1;

    -- loop principal: itera por cada mes/año
    LOOP
        FETCH cur_meses_anno INTO v_mes_anno;
        EXIT WHEN cur_meses_anno%NOTFOUND;

        -- reiniciar totalizadores mensuales
        v_monto_compras     := 0;
        v_puntos_compras    := 0;
        v_monto_avances     := 0;
        v_puntos_avances    := 0;
        v_monto_savances    := 0;
        v_puntos_savances   := 0;

        -- loop secundario: cursor con parámetro, itera por cada transacción del mes
        FOR regTran IN cur_transacciones(v_mes_anno) LOOP

            -- cálculo de puntos base: 250 por cada $100.000 del monto de la transacción
            v_puntos_calc := TRUNC(regTran.monto_transaccion / 100000) * v_puntos(1);

            -- verificar si el cliente es Dueña de Casa (30) o Pensionado (40)
            -- se calculan puntos extra según el monto total anual del cliente
            IF regTran.cod_tipo_cliente IN (30, 40) THEN

                -- obtener monto total anual de todas las transacciones del cliente en el año anterior
                SELECT NVL(SUM(t.monto_transaccion), 0)
                  INTO v_monto_anual
                  FROM transaccion_tarjeta_cliente t
                       JOIN tarjeta_cliente tc ON t.nro_tarjeta = tc.nro_tarjeta
                 WHERE tc.numrun = regTran.numrun
                   AND EXTRACT(YEAR FROM t.fecha_transaccion) = EXTRACT(YEAR FROM SYSDATE) - 1;

                -- aplicar puntos extra según tramo del monto anual (valores ingresados como BIND)
                IF v_monto_anual BETWEEN :b_tramo1_inf AND :b_tramo1_sup THEN
                    -- tramo 1: $500.000 - $700.000 → +300 extra por cada $100.000
                    v_puntos_calc := v_puntos_calc + TRUNC(regTran.monto_transaccion / 100000) * v_puntos(2);

                ELSIF v_monto_anual BETWEEN :b_tramo2_inf AND :b_tramo2_sup THEN
                    -- tramo 2: $700.001 - $900.000 → +550 extra por cada $100.000
                    v_puntos_calc := v_puntos_calc + TRUNC(regTran.monto_transaccion / 100000) * v_puntos(3);

                ELSIF v_monto_anual >= :b_tramo3_inf THEN
                    -- tramo 3: más de $900.000 → +700 extra por cada $100.000
                    v_puntos_calc := v_puntos_calc + TRUNC(regTran.monto_transaccion / 100000) * v_puntos(4);
                END IF;

            END IF;

            -- completar el registro de detalle
            reg_detalle.numrun                  := regTran.numrun;
            reg_detalle.dvrun                   := regTran.dvrun;
            reg_detalle.nro_tarjeta             := regTran.nro_tarjeta;
            reg_detalle.nro_transaccion         := regTran.nro_transaccion;
            reg_detalle.fecha_transaccion       := regTran.fecha_transaccion;
            reg_detalle.tipo_transaccion        := regTran.tipo_transaccion;
            reg_detalle.monto_transaccion       := regTran.monto_transaccion;
            reg_detalle.puntos_allthebest       := v_puntos_calc;

            -- grabar el registro de detalle
            INSERT INTO detalle_puntos_tarjeta_catb VALUES reg_detalle;

            -- acumular totalizadores mensuales según tipo de transacción
            CASE
                WHEN regTran.tipo_transaccion = 'Compras Tiendas Retail o Asociadas' THEN
                    v_monto_compras     := v_monto_compras + regTran.monto_transaccion;
                    v_puntos_compras    := v_puntos_compras + v_puntos_calc;
                WHEN regTran.tipo_transaccion = 'Avance en Efectivo' THEN
                    v_monto_avances     := v_monto_avances + regTran.monto_transaccion;
                    v_puntos_avances    := v_puntos_avances + v_puntos_calc;
                WHEN regTran.tipo_transaccion = 'Súper Avance en Efectivo' THEN
                    v_monto_savances    := v_monto_savances + regTran.monto_transaccion;
                    v_puntos_savances   := v_puntos_savances + v_puntos_calc;
            END CASE;

            v_cant_proc := v_cant_proc + 1;
        END LOOP;

        -- grabar el registro de resumen mensual
        INSERT INTO resumen_puntos_tarjeta_catb VALUES (
             v_mes_anno
            ,v_monto_compras
            ,v_puntos_compras
            ,v_monto_avances
            ,v_puntos_avances
            ,v_monto_savances
            ,v_puntos_savances
        );

    END LOOP;

    -- cerrar Variable de Cursor
    CLOSE cur_meses_anno;

    DBMS_OUTPUT.PUT_LINE('Cantidad de registros detalle procesados: ' || v_cant_proc);
    COMMIT;

EXCEPTION
    WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('ERR=' || SQLERRM);
        ROLLBACK;
END;
/


-- =====================================================================
-- CASO 2: APORTES A LA SBIF).
-- =====================================================================

SET SERVEROUTPUT ON;

DECLARE
    -- cursores
    -- principal: obtiene combinaciones únicas de mes/año + tipo de transacción
    --            solo para avances y súper avances del año actual
    CURSOR cur_meses_anno IS
        SELECT  TO_CHAR(t.fecha_transaccion, 'MMYYYY') AS mes_anno
               ,tt.nombre_tptran_tarjeta                AS tipo_transaccion
        FROM    transaccion_tarjeta_cliente t
                JOIN tipo_transaccion_tarjeta tt ON t.cod_tptran_tarjeta = tt.cod_tptran_tarjeta
        WHERE   EXTRACT(YEAR FROM t.fecha_transaccion) = EXTRACT(YEAR FROM SYSDATE)
          AND   tt.cod_tptran_tarjeta IN (102, 103)     -- 102=Avance, 103=Súper Avance
        GROUP BY TO_CHAR(t.fecha_transaccion, 'MMYYYY')
                ,tt.nombre_tptran_tarjeta
        ORDER BY 1, 2;

    -- secundario con parámetro: obtiene detalle de avances para un mes/año y tipo dado
    CURSOR cur_avances(p_mes_anno VARCHAR2, p_tipo_transaccion VARCHAR2) IS
        SELECT  c.numrun
               ,c.dvrun
               ,tc.nro_tarjeta
               ,t.nro_transaccion
               ,t.fecha_transaccion
               ,tt.nombre_tptran_tarjeta   AS tipo_transaccion
               ,t.monto_total_transaccion  -- monto con interés incluido
        FROM    transaccion_tarjeta_cliente t
                JOIN tarjeta_cliente tc      ON t.nro_tarjeta = tc.nro_tarjeta
                JOIN cliente c               ON tc.numrun = c.numrun
                JOIN tipo_transaccion_tarjeta tt ON t.cod_tptran_tarjeta = tt.cod_tptran_tarjeta
        WHERE   TO_CHAR(t.fecha_transaccion, 'MMYYYY') = p_mes_anno
          AND   tt.nombre_tptran_tarjeta = p_tipo_transaccion
        ORDER BY t.fecha_transaccion ASC
                ,c.numrun ASC;

    -- Tipos de dato
    -- tabla PL/SQL para almacenar los tramos de aporte desde la BD
    TYPE t_reg_tramo IS RECORD (
         tramo_inf   NUMBER(10)
        ,tramo_sup   NUMBER(10)
        ,porcentaje  NUMBER(2)
    );
    TYPE t_tabla_tramos IS TABLE OF t_reg_tramo INDEX BY BINARY_INTEGER;

    -- Registro PL/SQL para construir la fila de detalle
    reg_detalle     detalle_aporte_sbif%ROWTYPE;

    -- Variables de proceso
    v_tabla_tramos          t_tabla_tramos;         -- tramos cargados
    v_idx                   NUMBER;                 -- índice para cargar la tabla
    v_aporte_calc           NUMBER;                 -- aporte calculado por transacción
    v_cant_proc             NUMBER := 0;            -- cantidad de registros detalle procesados

    -- totalizadores mensuales para el resumen
    v_monto_total           NUMBER;
    v_aporte_total          NUMBER;

BEGIN
    -- PREPROCESO
    -- Cargar tramos de aporte desde la tabla TRAMO_APORTE_SBIF
    v_idx := 1;
    FOR regTramo IN (SELECT * FROM tramo_aporte_sbif ORDER BY tramo_inf_av_sav) LOOP
        v_tabla_tramos(v_idx).tramo_inf  := regTramo.tramo_inf_av_sav;
        v_tabla_tramos(v_idx).tramo_sup  := regTramo.tramo_sup_av_sav;
        v_tabla_tramos(v_idx).porcentaje := regTramo.porc_aporte_sbif;
        v_idx := v_idx + 1;
    END LOOP;

    -- TRUNCAR TABLAS de destino para permitir ejecuciones repetidas
    EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_APORTE_SBIF';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_APORTE_SBIF';

    -- loop principal: itera por cada mes/año + tipo de transacción
    FOR regMes IN cur_meses_anno LOOP

        -- reiniciar totalizadores mensuales
        v_monto_total   := 0;
        v_aporte_total  := 0;

        -- loop secundario: cursor con parámetro, itera por cada avance del mes y tipo
        FOR regAv IN cur_avances(regMes.mes_anno, regMes.tipo_transaccion) LOOP

            -- cálculo del aporte: buscar el tramo correspondiente al monto total
            v_aporte_calc := 0;
            FOR i IN 1..v_tabla_tramos.COUNT LOOP
                IF regAv.monto_total_transaccion BETWEEN v_tabla_tramos(i).tramo_inf
                                                     AND v_tabla_tramos(i).tramo_sup THEN
                    -- aplicar el porcentaje del tramo sobre el monto total (con interés)
                    v_aporte_calc := ROUND(regAv.monto_total_transaccion * v_tabla_tramos(i).porcentaje / 100);
                    EXIT;
                END IF;
            END LOOP;

            -- completar el registro de detalle
            reg_detalle.numrun                  := regAv.numrun;
            reg_detalle.dvrun                   := regAv.dvrun;
            reg_detalle.nro_tarjeta             := regAv.nro_tarjeta;
            reg_detalle.nro_transaccion         := regAv.nro_transaccion;
            reg_detalle.fecha_transaccion       := regAv.fecha_transaccion;
            reg_detalle.tipo_transaccion        := regAv.tipo_transaccion;
            reg_detalle.monto_transaccion       := regAv.monto_total_transaccion;
            reg_detalle.aporte_sbif             := v_aporte_calc;

            -- grabar el registro de detalle
            INSERT INTO detalle_aporte_sbif VALUES reg_detalle;

            -- acumular totalizadores mensuales
            v_monto_total   := v_monto_total + regAv.monto_total_transaccion;
            v_aporte_total  := v_aporte_total + v_aporte_calc;

            v_cant_proc := v_cant_proc + 1;
        END LOOP;

        -- grabar el registro de resumen mensual (solo si hubo transacciones)
        IF v_monto_total > 0 THEN
            INSERT INTO resumen_aporte_sbif VALUES (
                 regMes.mes_anno
                ,regMes.tipo_transaccion
                ,v_monto_total
                ,v_aporte_total
            );
        END IF;

    END LOOP;

    DBMS_OUTPUT.PUT_LINE('Cantidad de registros detalle procesados: ' || v_cant_proc);
    COMMIT;

EXCEPTION
    WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('ERR=' || SQLERRM);
        ROLLBACK;
END;
/