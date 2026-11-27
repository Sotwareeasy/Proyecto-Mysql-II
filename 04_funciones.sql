-- MediCita IPS | 04 Funciones
-- MySQL 8.0.16+ / 8.4 LTS. Datos académicos ficticios.
-- Cinco funciones de consulta. Las que leen tablas son NOT DETERMINISTIC READS SQL DATA: su resultado cambia al cambiar los datos. Ninguna adquiere bloqueos; el procedimiento que escribe se encarga de la concurrencia.
USE medicita_ips;
SET SESSION sql_mode='STRICT_TRANS_TABLES,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION';
SET SESSION time_zone='-05:00';

DROP FUNCTION IF EXISTS fn_edad;
DROP FUNCTION IF EXISTS fn_imc;
DROP FUNCTION IF EXISTS fn_tarifa_vigente;
DROP FUNCTION IF EXISTS fn_saldo_factura;
DROP FUNCTION IF EXISTS fn_medico_disponible;
DELIMITER $$
-- F-1: TIMESTAMPDIFF descuenta el cumpleaños aún no cumplido.
CREATE FUNCTION fn_edad(p_fecha_nacimiento DATE,p_fecha_ref DATE) RETURNS INT
DETERMINISTIC NO SQL
BEGIN
 IF p_fecha_nacimiento IS NULL OR p_fecha_ref IS NULL THEN RETURN NULL; END IF;
 IF p_fecha_nacimiento>p_fecha_ref THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La fecha de nacimiento supera la fecha de referencia'; END IF;
 RETURN TIMESTAMPDIFF(YEAR,p_fecha_nacimiento,p_fecha_ref);
END$$
-- F-2: centímetros a metros; NULL evita división por cero y datos ausentes.
CREATE FUNCTION fn_imc(p_peso_kg DECIMAL(6,2),p_talla_cm DECIMAL(5,2)) RETURNS DECIMAL(8,2)
DETERMINISTIC NO SQL
BEGIN
 IF p_talla_cm IS NULL OR p_talla_cm=0 OR p_peso_kg IS NULL THEN RETURN NULL; END IF;
 IF p_talla_cm<0 OR p_peso_kg<=0 THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Peso y talla deben ser positivos'; END IF;
 RETURN ROUND(p_peso_kg/POW(p_talla_cm/100,2),2);
END$$
-- F-3: se rechazan tanto ausencia como ambigüedad de tarifas; no se elige una fila arbitraria.
CREATE FUNCTION fn_tarifa_vigente(p_servicio BIGINT,p_plan BIGINT,p_fecha DATE) RETURNS DECIMAL(12,2)
NOT DETERMINISTIC READS SQL DATA
BEGIN
 DECLARE v_count INT; DECLARE v_price DECIMAL(12,2);
 SELECT COUNT(*),MAX(price) INTO v_count,v_price FROM service_rates
 WHERE service_id=p_servicio AND plan_id=p_plan AND valid_from<=p_fecha AND (valid_to IS NULL OR valid_to>=p_fecha);
 IF v_count=0 THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='No existe tarifa vigente para servicio, plan y fecha'; END IF;
 IF v_count>1 THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Existen tarifas superpuestas; corrija el catálogo'; END IF;
 RETURN v_price;
END$$
-- F-4: factura inexistente es un error; la anulada tiene saldo cero sin desaparecer.
CREATE FUNCTION fn_saldo_factura(p_factura BIGINT) RETURNS DECIMAL(12,2)
NOT DETERMINISTIC READS SQL DATA
BEGIN
 DECLARE v_total DECIMAL(12,2); DECLARE v_status VARCHAR(15); DECLARE v_count INT;
 SELECT COUNT(*),MAX(total),MAX(status) INTO v_count,v_total,v_status FROM invoices WHERE id=p_factura;
 IF v_count=0 THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La factura no existe'; END IF;
 IF v_status='ANULADA' THEN RETURN 0; END IF;
 RETURN v_total-(SELECT COALESCE(SUM(amount),0) FROM payments WHERE invoice_id=p_factura);
END$$
-- F-5: intervalos [inicio,fin); citas adyacentes son válidas; cualquier cruce con novedad bloquea.
CREATE FUNCTION fn_medico_disponible(p_medico BIGINT,p_inicio DATETIME,p_duracion_min INT) RETURNS TINYINT
NOT DETERMINISTIC READS SQL DATA
BEGIN
 DECLARE v_end DATETIME;
 IF p_inicio IS NULL OR p_duracion_min IS NULL OR p_duracion_min<=0 THEN RETURN 0; END IF;
 SET v_end=DATE_ADD(p_inicio,INTERVAL p_duracion_min MINUTE);
 IF NOT EXISTS(SELECT 1 FROM doctors WHERE id=p_medico AND is_active) THEN RETURN 0; END IF;
 IF DATE(v_end)<>DATE(p_inicio) THEN RETURN 0; END IF;
 IF NOT EXISTS(SELECT 1 FROM doctor_schedules WHERE doctor_id=p_medico AND weekday=WEEKDAY(p_inicio) AND start_time<=TIME(p_inicio) AND end_time>=TIME(v_end)) THEN RETURN 0; END IF;
 IF EXISTS(SELECT 1 FROM doctor_absences WHERE doctor_id=p_medico AND starts_at<v_end AND ends_at>p_inicio) THEN RETURN 0; END IF;
 IF EXISTS(SELECT 1 FROM appointments WHERE doctor_id=p_medico AND status<>'CANCELADA' AND starts_at<v_end AND ends_at>p_inicio) THEN RETURN 0; END IF;
 RETURN 1;
END$$
DELIMITER ;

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

CALL sp_test_assert(fn_edad('2000-12-01','2026-11-30')=25,'F1 descuenta cumpleaños pendiente');
-- ⚠️ ESPERADO: ERROR 1644 F1 fecha imposible
CALL sp_test_expect('SELECT fn_edad(''2030-01-01'',''2026-11-30'')',1644);
CALL sp_test_assert(fn_imc(70,170)=24.22 AND fn_imc(70,0) IS NULL,'F2 IMC y talla cero');
-- ⚠️ ESPERADO: ERROR 1644 F2 peso negativo
CALL sp_test_expect('SELECT fn_imc(-1,170)',1644);
SET @svc=(SELECT id FROM services ORDER BY id LIMIT 1);
SET @plan=(SELECT id FROM plans WHERE code='PARTICULAR');
CALL sp_test_assert(fn_tarifa_vigente(@svc,@plan,'2026-11-15')>fn_tarifa_vigente(@svc,@plan,'2026-10-15'),'F3 respeta la vigencia histórica');
-- ⚠️ ESPERADO: ERROR 1644 F3 tarifa ausente
CALL sp_test_expect('SELECT fn_tarifa_vigente(-1,-1,''2026-11-15'')',1644);
SET @paid=(SELECT id FROM invoices WHERE status='PAGADA' LIMIT 1);
CALL sp_test_assert(fn_saldo_factura(@paid)=0,'F4 factura pagada sin saldo');
-- ⚠️ ESPERADO: ERROR 1644 F4 factura inexistente
CALL sp_test_expect('SELECT fn_saldo_factura(-1)',1644);
SET @doc=(SELECT id FROM doctors WHERE medical_license='RM01');
CALL sp_test_assert(fn_medico_disponible(@doc,'2026-12-01 10:00:00',20)=1,'F5 intervalo libre');
CALL sp_test_assert(fn_medico_disponible(@doc,'2026-12-01 08:00:00',20)=0,'F5 rechaza cruce');
CALL sp_test_assert(fn_medico_disponible(@doc,'2026-12-10 10:00:00',20)=0,'F5 rechaza vacaciones');

DROP PROCEDURE IF EXISTS sp_test_expect;
DROP PROCEDURE IF EXISTS sp_test_assert;
