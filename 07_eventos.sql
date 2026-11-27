-- MediCita IPS | 07 Eventos
-- MySQL 8.0.16+ / 8.4 LTS. Datos académicos ficticios.
-- Cinco eventos se programan a dos segundos para demostrar ejecución real; fechas de negocio fijas, nunca CURDATE. Cada evento se deshabilita al terminar. En producción cambiar a EVERY 1 DAY o EVERY 1 MONTH y calcular un corte operativo.
USE medicita_ips;
SET SESSION sql_mode='STRICT_TRANS_TABLES,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION';
SET SESSION time_zone='-05:00';

-- Auxiliares de prueba efímeros: no son objetos funcionales del sistema.
DROP PROCEDURE IF EXISTS sp_test_expect;
DROP PROCEDURE IF EXISTS sp_test_assert;
DELIMITER $$
CREATE PROCEDURE sp_test_expect(IN p_sql TEXT, IN p_expected INT)
SQL SECURITY INVOKER
BEGIN
 DECLARE v_code INT DEFAULT 0; DECLARE v_message TEXT;
 SET @test_sql=p_sql;
 BEGIN
  DECLARE CONTINUE HANDLER FOR SQLEXCEPTION, SQLWARNING BEGIN GET DIAGNOSTICS CONDITION 1 v_code=MYSQL_ERRNO,v_message=MESSAGE_TEXT; END;
  PREPARE test_statement FROM @test_sql;
  IF v_code=0 THEN EXECUTE test_statement; DEALLOCATE PREPARE test_statement; END IF;
 END;
 IF v_code<>p_expected THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Prueba fallida: no se obtuvo el error esperado'; END IF;
 SELECT 'ERROR_ESPERADO_OK' AS result,p_expected AS error_code,v_message AS message;
END$$
CREATE PROCEDURE sp_test_assert(IN p_ok BOOLEAN,IN p_message VARCHAR(250))
SQL SECURITY INVOKER
BEGIN
 IF p_ok IS NULL OR NOT p_ok THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT=p_message; END IF;
 SELECT 'PRUEBA_OK' AS result,p_message AS test;
END$$
DELIMITER ;

-- Requiere instalador con permiso administrativo; el rol admin de la aplicación no recibe privilegios globales.
SET @previous_event_scheduler=@@GLOBAL.event_scheduler;
SET GLOBAL event_scheduler=ON;
UPDATE patient_affiliations SET is_active=TRUE WHERE end_date='2026-11-15';

-- E1: cierre de noviembre; T3 registra cada cambio con actor del sistema.
DROP EVENT IF EXISTS evt_marcar_inasistencias_diario;
DELIMITER $$
CREATE EVENT evt_marcar_inasistencias_diario
ON SCHEDULE AT CURRENT_TIMESTAMP + INTERVAL 2 SECOND
ON COMPLETION PRESERVE ENABLE
DO
BEGIN
 UPDATE appointments SET status='NO_ASISTIO',changed_at='2026-12-01 00:00:00',changed_by=(SELECT id FROM users WHERE username='sistema') WHERE status IN('PROGRAMADA','CONFIRMADA') AND starts_at<'2026-12-01 00:00:00';
END$$
DELIMITER ;
SELECT SLEEP(4);
CALL sp_test_assert((SELECT COUNT(*)=0 FROM appointments WHERE starts_at<'2026-12-01' AND status IN('PROGRAMADA','CONFIRMADA')),'E1 ejecutado correctamente');
ALTER EVENT evt_marcar_inasistencias_diario DISABLE;

-- E2: encola recordatorio para citas de mañana; no simula un envío a un proveedor real. UNIQUE asegura idempotencia.
DROP EVENT IF EXISTS evt_generar_recordatorios_diario;
DELIMITER $$
CREATE EVENT evt_generar_recordatorios_diario
ON SCHEDULE AT CURRENT_TIMESTAMP + INTERVAL 2 SECOND
ON COMPLETION PRESERVE ENABLE
DO
BEGIN
 INSERT INTO reminders(appointment_id,channel,status,scheduled_for) SELECT a.id,CASE WHEN p.email IS NULL THEN 'SMS' ELSE 'CORREO' END,'PENDIENTE','2026-11-30' FROM appointments a JOIN patients p ON p.id=a.patient_id WHERE a.starts_at>='2026-12-01' AND a.starts_at<'2026-12-02' AND a.status IN('PROGRAMADA','CONFIRMADA') AND NOT EXISTS(SELECT 1 FROM reminders r WHERE r.appointment_id=a.id) ON DUPLICATE KEY UPDATE appointment_id=VALUES(appointment_id);
END$$
DELIMITER ;
SELECT SLEEP(4);
CALL sp_test_assert((SELECT COUNT(*)=9 FROM reminders r JOIN appointments a ON a.id=r.appointment_id WHERE a.starts_at>='2026-12-01' AND a.starts_at<'2026-12-02'),'E2 ejecutado correctamente');
ALTER EVENT evt_generar_recordatorios_diario DISABLE;

-- E3: inactiva las afiliaciones vencidas; la cobertura histórica sigue consultándose por fechas.
DROP EVENT IF EXISTS evt_vencer_afiliaciones_diario;
DELIMITER $$
CREATE EVENT evt_vencer_afiliaciones_diario
ON SCHEDULE AT CURRENT_TIMESTAMP + INTERVAL 2 SECOND
ON COMPLETION PRESERVE ENABLE
DO
BEGIN
 UPDATE patient_affiliations SET is_active=FALSE WHERE is_active AND end_date<'2026-11-30';
END$$
DELIMITER ;
SELECT SLEEP(4);
CALL sp_test_assert((SELECT COUNT(*)=0 FROM patient_affiliations WHERE end_date<'2026-11-30' AND is_active),'E3 ejecutado correctamente');
ALTER EVENT evt_vencer_afiliaciones_diario DISABLE;

-- E4: más de treinta días exactos, sin cambiar pagadas ni anuladas.
DROP EVENT IF EXISTS evt_marcar_facturas_vencidas_diario;
DELIMITER $$
CREATE EVENT evt_marcar_facturas_vencidas_diario
ON SCHEDULE AT CURRENT_TIMESTAMP + INTERVAL 2 SECOND
ON COMPLETION PRESERVE ENABLE
DO
BEGIN
 UPDATE invoices SET status='VENCIDA' WHERE status IN('PENDIENTE','PARCIAL') AND DATE_ADD(issued_at,INTERVAL 30 DAY)<'2026-11-30 23:59:59';
END$$
DELIMITER ;
SELECT SLEEP(4);
CALL sp_test_assert((SELECT COUNT(*)=0 FROM invoices WHERE status IN('PENDIENTE','PARCIAL') AND DATE_ADD(issued_at,INTERVAL 30 DAY)<'2026-11-30 23:59:59'),'E4 ejecutado correctamente');
ALTER EVENT evt_marcar_facturas_vencidas_diario DISABLE;

-- E5: resumen por mes de atención, sin anuladas en el importe; UPSERT evita duplicar al reejecutar.
DROP EVENT IF EXISTS evt_resumen_produccion_mensual;
DELIMITER $$
CREATE EVENT evt_resumen_produccion_mensual
ON SCHEDULE AT CURRENT_TIMESTAMP + INTERVAL 2 SECOND
ON COMPLETION PRESERVE ENABLE
DO
BEGIN
 INSERT INTO monthly_production_summary(doctor_id,month_start,encounter_count,billed_total,generated_at) SELECT d.id,'2026-11-01',COUNT(e.id),COALESCE(SUM(CASE WHEN i.status<>'ANULADA' THEN i.total ELSE 0 END),0),'2026-12-01 00:00:00' FROM doctors d LEFT JOIN appointments a ON a.doctor_id=d.id LEFT JOIN encounters e ON e.appointment_id=a.id AND e.attended_at>='2026-11-01' AND e.attended_at<'2026-12-01' LEFT JOIN invoices i ON i.encounter_id=e.id GROUP BY d.id ON DUPLICATE KEY UPDATE encounter_count=VALUES(encounter_count),billed_total=VALUES(billed_total),generated_at=VALUES(generated_at);
END$$
DELIMITER ;
SELECT SLEEP(4);
CALL sp_test_assert((SELECT COUNT(*)=10 FROM monthly_production_summary WHERE month_start='2026-11-01'),'E5 ejecutado correctamente');
ALTER EVENT evt_resumen_produccion_mensual DISABLE;

-- Repetir E2 y E5 demuestra idempotencia y ausencia de duplicados.
ALTER EVENT evt_generar_recordatorios_diario ON SCHEDULE AT CURRENT_TIMESTAMP + INTERVAL 2 SECOND ENABLE;
ALTER EVENT evt_resumen_produccion_mensual ON SCHEDULE AT CURRENT_TIMESTAMP + INTERVAL 2 SECOND ENABLE;
SELECT SLEEP(4);
CALL sp_test_assert((SELECT COUNT(*)=9 FROM reminders r JOIN appointments a ON a.id=r.appointment_id WHERE a.starts_at>='2026-12-01' AND a.starts_at<'2026-12-02'),'E2 repetido sin recordatorios duplicados');
CALL sp_test_assert((SELECT COUNT(*)=10 FROM monthly_production_summary WHERE month_start='2026-11-01'),'E5 repetido sin resúmenes duplicados');
ALTER EVENT evt_generar_recordatorios_diario DISABLE;
ALTER EVENT evt_resumen_produccion_mensual DISABLE;
CALL sp_test_assert((SELECT COUNT(*)=5 FROM information_schema.events WHERE event_schema='medicita_ips' AND status='DISABLED'),'Cinco eventos de prueba deshabilitados');
SET GLOBAL event_scheduler=@previous_event_scheduler;

DROP PROCEDURE IF EXISTS sp_test_expect;
DROP PROCEDURE IF EXISTS sp_test_assert;
