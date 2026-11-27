-- MediCita IPS | 08 DCL
-- MySQL 8.0.16+ / 8.4 LTS. Datos académicos ficticios.
-- Instalar con cuenta DBA. Cinco roles y cinco cuentas de práctica locales; sin privilegios globales para los roles. Las pruebas de permisos usan conexiones separadas con mysql.exe y quedan documentadas al final.
USE medicita_ips;
SET SESSION sql_mode='STRICT_TRANS_TABLES,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION';
SET SESSION time_zone='-05:00';
-- Procedimiento obligatorio adicional DCL: conserva factura y motivo; mismo bloqueo que registrar abono.
DROP PROCEDURE IF EXISTS sp_anular_factura;
DELIMITER $
CREATE PROCEDURE sp_anular_factura(IN p_factura BIGINT,IN p_fecha DATETIME,IN p_motivo VARCHAR(250))
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE v_status VARCHAR(15); DECLARE v_issued DATETIME; DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 IF p_motivo IS NULL OR TRIM(p_motivo)='' THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El motivo de anulación es obligatorio'; END IF;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 SELECT status,issued_at INTO v_status,v_issued FROM invoices WHERE id=p_factura FOR UPDATE;
 IF v_status IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La factura no existe'; END IF;
 IF v_status='ANULADA' THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La factura ya está anulada'; END IF;
 IF p_fecha IS NULL OR p_fecha<v_issued THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La anulación no puede preceder a la emisión'; END IF;
 IF EXISTS(SELECT 1 FROM payments WHERE invoice_id=p_factura) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='No se puede anular una factura con abonos'; END IF;
 UPDATE invoices SET status='ANULADA',voided_at=p_fecha,void_reason=TRIM(p_motivo) WHERE id=p_factura;
 COMMIT;
END$
DELIMITER ;

DROP USER IF EXISTS 'medicita_recepcion'@'localhost';
DROP ROLE IF EXISTS 'rol_recepcion';
CREATE ROLE 'rol_recepcion';
CREATE USER 'medicita_recepcion'@'localhost' IDENTIFIED BY 'MediCita_Practica_2026!';
GRANT 'rol_recepcion' TO 'medicita_recepcion'@'localhost';
SET DEFAULT ROLE 'rol_recepcion' TO 'medicita_recepcion'@'localhost';

DROP USER IF EXISTS 'medicita_medico'@'localhost';
DROP ROLE IF EXISTS 'rol_medico';
CREATE ROLE 'rol_medico';
CREATE USER 'medicita_medico'@'localhost' IDENTIFIED BY 'MediCita_Practica_2026!';
GRANT 'rol_medico' TO 'medicita_medico'@'localhost';
SET DEFAULT ROLE 'rol_medico' TO 'medicita_medico'@'localhost';

DROP USER IF EXISTS 'medicita_facturacion'@'localhost';
DROP ROLE IF EXISTS 'rol_facturacion';
CREATE ROLE 'rol_facturacion';
CREATE USER 'medicita_facturacion'@'localhost' IDENTIFIED BY 'MediCita_Practica_2026!';
GRANT 'rol_facturacion' TO 'medicita_facturacion'@'localhost';
SET DEFAULT ROLE 'rol_facturacion' TO 'medicita_facturacion'@'localhost';

DROP USER IF EXISTS 'medicita_auditor'@'localhost';
DROP ROLE IF EXISTS 'rol_auditor';
CREATE ROLE 'rol_auditor';
CREATE USER 'medicita_auditor'@'localhost' IDENTIFIED BY 'MediCita_Practica_2026!';
GRANT 'rol_auditor' TO 'medicita_auditor'@'localhost';
SET DEFAULT ROLE 'rol_auditor' TO 'medicita_auditor'@'localhost';

DROP USER IF EXISTS 'medicita_admin'@'localhost';
DROP ROLE IF EXISTS 'rol_admin_bd';
CREATE ROLE 'rol_admin_bd';
CREATE USER 'medicita_admin'@'localhost' IDENTIFIED BY 'MediCita_Practica_2026!';
GRANT 'rol_admin_bd' TO 'medicita_admin'@'localhost';
SET DEFAULT ROLE 'rol_admin_bd' TO 'medicita_admin'@'localhost';

DROP VIEW IF EXISTS v_my_appointments;
CREATE SQL SECURITY DEFINER VIEW v_my_appointments AS SELECT a.* FROM appointments a JOIN users u ON u.doctor_id=a.doctor_id WHERE u.username=SUBSTRING_INDEX(USER(),'@',1) AND u.profile='MEDICO';

DROP VIEW IF EXISTS v_my_encounters;
CREATE SQL SECURITY DEFINER VIEW v_my_encounters AS SELECT e.* FROM encounters e JOIN appointments a ON a.id=e.appointment_id JOIN users u ON u.doctor_id=a.doctor_id WHERE u.username=SUBSTRING_INDEX(USER(),'@',1) AND u.profile='MEDICO';

DROP VIEW IF EXISTS v_my_vital_signs;
CREATE SQL SECURITY DEFINER VIEW v_my_vital_signs AS SELECT t.* FROM vital_signs t JOIN v_my_encounters e ON e.id=t.encounter_id;

DROP VIEW IF EXISTS v_my_encounter_diagnoses;
CREATE SQL SECURITY DEFINER VIEW v_my_encounter_diagnoses AS SELECT t.* FROM encounter_diagnoses t JOIN v_my_encounters e ON e.id=t.encounter_id;

DROP VIEW IF EXISTS v_my_encounter_services;
CREATE SQL SECURITY DEFINER VIEW v_my_encounter_services AS SELECT t.* FROM encounter_services t JOIN v_my_encounters e ON e.id=t.encounter_id;

DROP VIEW IF EXISTS v_my_prescriptions;
CREATE SQL SECURITY DEFINER VIEW v_my_prescriptions AS SELECT t.* FROM prescriptions t JOIN v_my_encounters e ON e.id=t.encounter_id;

DROP VIEW IF EXISTS v_my_lab_orders;
CREATE SQL SECURITY DEFINER VIEW v_my_lab_orders AS SELECT t.* FROM lab_orders t JOIN v_my_encounters e ON e.id=t.encounter_id;

DROP VIEW IF EXISTS v_my_prescription_items;
CREATE SQL SECURITY DEFINER VIEW v_my_prescription_items AS SELECT t.* FROM prescription_items t JOIN v_my_prescriptions p ON p.id=t.prescription_id;

DROP VIEW IF EXISTS v_my_lab_order_items;
CREATE SQL SECURITY DEFINER VIEW v_my_lab_order_items AS SELECT t.* FROM lab_order_items t JOIN v_my_lab_orders o ON o.id=t.lab_order_id;

DROP VIEW IF EXISTS v_my_lab_results;
CREATE SQL SECURITY DEFINER VIEW v_my_lab_results AS SELECT t.* FROM lab_results t JOIN v_my_lab_order_items i ON i.id=t.lab_order_item_id;

DROP VIEW IF EXISTS v_billing_encounters;
CREATE SQL SECURITY DEFINER VIEW v_billing_encounters AS SELECT e.id,e.appointment_id,e.attended_at,a.patient_id,a.doctor_id,a.specialty_id FROM encounters e JOIN appointments a ON a.id=e.appointment_id;
GRANT SELECT ON medicita_ips.patients TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.patient_phones TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.emergency_contacts TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.document_types TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.insurers TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.plans TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.patient_affiliations TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.doctors TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.specialties TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.doctor_specialties TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.branches TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.consulting_rooms TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.doctor_branches TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.doctor_schedules TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.doctor_absences TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.appointment_types TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.cancellation_reasons TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.appointments TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.appointment_status_history TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.reminders TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.satisfaction_surveys TO 'rol_recepcion';
GRANT SELECT(id,username,display_name,profile) ON medicita_ips.users TO 'rol_recepcion';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_registrar_paciente TO 'rol_recepcion';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_agendar_cita TO 'rol_recepcion';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_cancelar_cita TO 'rol_recepcion';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_confirmar_cita TO 'rol_recepcion';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_registrar_encuesta TO 'rol_recepcion';
GRANT SELECT ON medicita_ips.patients TO 'rol_medico';
GRANT SELECT ON medicita_ips.patient_phones TO 'rol_medico';
GRANT SELECT ON medicita_ips.emergency_contacts TO 'rol_medico';
GRANT SELECT ON medicita_ips.doctors TO 'rol_medico';
GRANT SELECT ON medicita_ips.specialties TO 'rol_medico';
GRANT SELECT ON medicita_ips.doctor_specialties TO 'rol_medico';
GRANT SELECT ON medicita_ips.branches TO 'rol_medico';
GRANT SELECT ON medicita_ips.consulting_rooms TO 'rol_medico';
GRANT SELECT ON medicita_ips.appointment_types TO 'rol_medico';
GRANT SELECT ON medicita_ips.diagnoses TO 'rol_medico';
GRANT SELECT ON medicita_ips.services TO 'rol_medico';
GRANT SELECT ON medicita_ips.medications TO 'rol_medico';
GRANT SELECT ON medicita_ips.active_ingredients TO 'rol_medico';
GRANT SELECT ON medicita_ips.medication_active_ingredients TO 'rol_medico';
GRANT SELECT ON medicita_ips.patient_allergies TO 'rol_medico';
GRANT SELECT ON medicita_ips.lab_tests TO 'rol_medico';
GRANT SELECT ON medicita_ips.v_my_appointments TO 'rol_medico';
GRANT SELECT ON medicita_ips.v_my_encounters TO 'rol_medico';
GRANT SELECT ON medicita_ips.v_my_vital_signs TO 'rol_medico';
GRANT SELECT ON medicita_ips.v_my_encounter_diagnoses TO 'rol_medico';
GRANT SELECT ON medicita_ips.v_my_encounter_services TO 'rol_medico';
GRANT SELECT ON medicita_ips.v_my_prescriptions TO 'rol_medico';
GRANT SELECT ON medicita_ips.v_my_lab_orders TO 'rol_medico';
GRANT SELECT ON medicita_ips.v_my_prescription_items TO 'rol_medico';
GRANT SELECT ON medicita_ips.v_my_lab_order_items TO 'rol_medico';
GRANT SELECT ON medicita_ips.v_my_lab_results TO 'rol_medico';
GRANT SELECT(id,username,display_name,profile,doctor_id) ON medicita_ips.users TO 'rol_medico';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_registrar_atencion TO 'rol_medico';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_registrar_signos TO 'rol_medico';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_agregar_diagnostico TO 'rol_medico';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_agregar_servicio TO 'rol_medico';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_registrar_formula TO 'rol_medico';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_registrar_alergia TO 'rol_medico';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_ordenar_laboratorio TO 'rol_medico';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_registrar_resultado TO 'rol_medico';
GRANT SELECT ON medicita_ips.v_billing_encounters TO 'rol_facturacion';
GRANT SELECT ON medicita_ips.services TO 'rol_facturacion';
GRANT SELECT ON medicita_ips.service_rates TO 'rol_facturacion';
GRANT SELECT ON medicita_ips.plans TO 'rol_facturacion';
GRANT SELECT ON medicita_ips.insurers TO 'rol_facturacion';
GRANT SELECT ON medicita_ips.invoices TO 'rol_facturacion';
GRANT SELECT ON medicita_ips.invoice_items TO 'rol_facturacion';
GRANT SELECT ON medicita_ips.payments TO 'rol_facturacion';
GRANT SELECT ON medicita_ips.payment_methods TO 'rol_facturacion';
GRANT SELECT ON medicita_ips.monthly_production_summary TO 'rol_facturacion';
GRANT SELECT(id,first_name,last_name) ON medicita_ips.patients TO 'rol_facturacion';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_facturar_atencion TO 'rol_facturacion';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_registrar_abono TO 'rol_facturacion';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_anular_factura TO 'rol_facturacion';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_reporte_produccion TO 'rol_facturacion';
GRANT EXECUTE ON FUNCTION medicita_ips.fn_saldo_factura TO 'rol_facturacion';
GRANT SELECT ON medicita_ips.document_types TO 'rol_auditor';
GRANT SELECT ON medicita_ips.insurers TO 'rol_auditor';
GRANT SELECT ON medicita_ips.plans TO 'rol_auditor';
GRANT SELECT ON medicita_ips.patient_affiliations TO 'rol_auditor';
GRANT SELECT ON medicita_ips.doctors TO 'rol_auditor';
GRANT SELECT ON medicita_ips.specialties TO 'rol_auditor';
GRANT SELECT ON medicita_ips.doctor_specialties TO 'rol_auditor';
GRANT SELECT ON medicita_ips.branches TO 'rol_auditor';
GRANT SELECT ON medicita_ips.consulting_rooms TO 'rol_auditor';
GRANT SELECT ON medicita_ips.doctor_branches TO 'rol_auditor';
GRANT SELECT ON medicita_ips.doctor_schedules TO 'rol_auditor';
GRANT SELECT ON medicita_ips.doctor_absences TO 'rol_auditor';
GRANT SELECT ON medicita_ips.appointment_types TO 'rol_auditor';
GRANT SELECT ON medicita_ips.cancellation_reasons TO 'rol_auditor';
GRANT SELECT ON medicita_ips.users TO 'rol_auditor';
GRANT SELECT ON medicita_ips.appointments TO 'rol_auditor';
GRANT SELECT ON medicita_ips.appointment_status_history TO 'rol_auditor';
GRANT SELECT ON medicita_ips.reminders TO 'rol_auditor';
GRANT SELECT ON medicita_ips.satisfaction_surveys TO 'rol_auditor';
GRANT SELECT ON medicita_ips.encounters TO 'rol_auditor';
GRANT SELECT ON medicita_ips.vital_signs TO 'rol_auditor';
GRANT SELECT ON medicita_ips.diagnoses TO 'rol_auditor';
GRANT SELECT ON medicita_ips.encounter_diagnoses TO 'rol_auditor';
GRANT SELECT ON medicita_ips.services TO 'rol_auditor';
GRANT SELECT ON medicita_ips.encounter_services TO 'rol_auditor';
GRANT SELECT ON medicita_ips.active_ingredients TO 'rol_auditor';
GRANT SELECT ON medicita_ips.medications TO 'rol_auditor';
GRANT SELECT ON medicita_ips.medication_active_ingredients TO 'rol_auditor';
GRANT SELECT ON medicita_ips.patient_allergies TO 'rol_auditor';
GRANT SELECT ON medicita_ips.prescriptions TO 'rol_auditor';
GRANT SELECT ON medicita_ips.prescription_items TO 'rol_auditor';
GRANT SELECT ON medicita_ips.lab_tests TO 'rol_auditor';
GRANT SELECT ON medicita_ips.lab_orders TO 'rol_auditor';
GRANT SELECT ON medicita_ips.lab_order_items TO 'rol_auditor';
GRANT SELECT ON medicita_ips.lab_results TO 'rol_auditor';
GRANT SELECT ON medicita_ips.service_rates TO 'rol_auditor';
GRANT SELECT ON medicita_ips.invoices TO 'rol_auditor';
GRANT SELECT ON medicita_ips.invoice_items TO 'rol_auditor';
GRANT SELECT ON medicita_ips.payment_methods TO 'rol_auditor';
GRANT SELECT ON medicita_ips.payments TO 'rol_auditor';
GRANT SELECT ON medicita_ips.monthly_production_summary TO 'rol_auditor';
GRANT SELECT(id,first_name,last_name,birth_date,sex) ON medicita_ips.patients TO 'rol_auditor';
GRANT ALL PRIVILEGES ON medicita_ips.* TO 'rol_admin_bd';
SHOW GRANTS FOR 'medicita_recepcion'@'localhost' USING 'rol_recepcion';
SHOW GRANTS FOR 'medicita_medico'@'localhost' USING 'rol_medico';
SHOW GRANTS FOR 'medicita_facturacion'@'localhost' USING 'rol_facturacion';
SHOW GRANTS FOR 'medicita_auditor'@'localhost' USING 'rol_auditor';
SHOW GRANTS FOR 'medicita_admin'@'localhost' USING 'rol_admin_bd';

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

-- Anulación: el caso válido se conserva como evidencia contable, sin borrar ni refacturar.
SET @void=(SELECT id FROM invoices WHERE status IN('PENDIENTE','VENCIDA') AND NOT EXISTS(SELECT 1 FROM payments WHERE invoice_id=invoices.id) ORDER BY id DESC LIMIT 1);
CALL sp_anular_factura(@void,'2026-11-30 18:00:00','Prueba de anulación documentada');
CALL sp_test_assert((SELECT status='ANULADA' AND void_reason='Prueba de anulación documentada' FROM invoices WHERE id=@void),'DCL anulación autorizada con motivo');
-- ⚠️ ESPERADO: ERROR 1644 Anulación de factura inexistente
CALL sp_test_expect('CALL sp_anular_factura(-1,''2026-11-30 18:00:00'',''Prueba'')',1644);
-- ⚠️ ESPERADO: ERROR 1644 Factura ya anulada
CALL sp_test_expect('CALL sp_anular_factura(@void,''2026-11-30 18:00:00'',''Repetición'')',1644);
-- ⚠️ ESPERADO: ERROR 1644 Motivo vacío
CALL sp_test_expect('CALL sp_anular_factura(@void,''2026-11-30 18:00:00'','' '')',1644);
SET @with_payment=(SELECT invoice_id FROM payments LIMIT 1);
-- ⚠️ ESPERADO: ERROR 1644 Factura con abonos
CALL sp_test_expect('CALL sp_anular_factura(@with_payment,''2026-11-30 18:00:00'',''Prueba'')',1644);
-- Refrescar noviembre después de la anulación de prueba para que el resumen quede consistente.
INSERT INTO monthly_production_summary(doctor_id,month_start,encounter_count,billed_total,generated_at) SELECT d.id,'2026-11-01',COUNT(e.id),COALESCE(SUM(CASE WHEN i.status<>'ANULADA' THEN i.total ELSE 0 END),0),'2026-12-01 00:00:00' FROM doctors d LEFT JOIN appointments a ON a.doctor_id=d.id LEFT JOIN encounters e ON e.appointment_id=a.id AND e.attended_at>='2026-11-01' AND e.attended_at<'2026-12-01' LEFT JOIN invoices i ON i.encounter_id=e.id GROUP BY d.id ON DUPLICATE KEY UPDATE encounter_count=VALUES(encounter_count),billed_total=VALUES(billed_total),generated_at=VALUES(generated_at);

DROP PROCEDURE IF EXISTS sp_test_expect;
DROP PROCEDURE IF EXISTS sp_test_assert;

-- PRUEBAS DE PERMISOS EN SESIONES REALES
-- Ejecutar scripts/validar_proyecto.py con el cliente MySQL 26.10 instalado.
-- También puede abrir otra ventana del Command Line Client e iniciar sesión con cada cuenta.
-- Contraseña académica: MediCita_Practica_2026!
-- Recepción: SELECT COUNT(*) FROM patients; permitido.
-- ⚠️ ESPERADO: ERROR 1142 UPDATE appointments SET status='CONFIRMADA' WHERE id=-1;
-- Médico: SELECT * FROM v_my_appointments; permitido y filtrado a RM01.
-- ⚠️ ESPERADO: ERROR 1142 SELECT * FROM invoices;
-- Facturación: SELECT * FROM invoices LIMIT 1; permitido.
-- ⚠️ ESPERADO: ERROR 1142 UPDATE invoices SET status='PAGADA' WHERE id=-1;
-- Auditor: SELECT id,first_name,last_name FROM patients LIMIT 1; permitido.
-- ⚠️ ESPERADO: ERROR 1143 SELECT document_number FROM patients;
-- Admin BD: SELECT COUNT(*) FROM appointments; permitido.
-- ⚠️ ESPERADO: ERROR 1142 SELECT * FROM mysql.user;
-- Se adjunta verificacion/permisos.txt con salidas reales del cliente.

-- LIMPIEZA OPCIONAL: ejecutar solo después de evaluar, por eso permanece comentada.
-- DROP USER IF EXISTS 'medicita_recepcion'@'localhost';
-- DROP ROLE IF EXISTS 'rol_recepcion';
-- DROP USER IF EXISTS 'medicita_medico'@'localhost';
-- DROP ROLE IF EXISTS 'rol_medico';
-- DROP USER IF EXISTS 'medicita_facturacion'@'localhost';
-- DROP ROLE IF EXISTS 'rol_facturacion';
-- DROP USER IF EXISTS 'medicita_auditor'@'localhost';
-- DROP ROLE IF EXISTS 'rol_auditor';
-- DROP USER IF EXISTS 'medicita_admin'@'localhost';
-- DROP ROLE IF EXISTS 'rol_admin_bd';
-- DROP EVENT IF EXISTS evt_marcar_inasistencias_diario;
-- DROP EVENT IF EXISTS evt_generar_recordatorios_diario;
-- DROP EVENT IF EXISTS evt_vencer_afiliaciones_diario;
-- DROP EVENT IF EXISTS evt_marcar_facturas_vencidas_diario;
-- DROP EVENT IF EXISTS evt_resumen_produccion_mensual;
-- DROP DATABASE IF EXISTS medicita_ips;

-- EVIDENCIA REAL DE MYSQL 26.10.0 (ejecución de esta entrega)
-- Grants for medicita_recepcion@localhost
-- GRANT USAGE ON *.* TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`appointment_status_history` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`appointment_types` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`appointments` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`branches` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`cancellation_reasons` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`consulting_rooms` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`doctor_absences` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`doctor_branches` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`doctor_schedules` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`doctor_specialties` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`doctors` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`document_types` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`emergency_contacts` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`insurers` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`patient_affiliations` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`patient_phones` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`patients` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`plans` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`reminders` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`satisfaction_surveys` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`specialties` TO `medicita_recepcion`@`localhost`
-- GRANT SELECT (`display_name`, `id`, `profile`, `username`) ON `medicita_ips`.`users` TO `medicita_recepcion`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_agendar_cita` TO `medicita_recepcion`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_cancelar_cita` TO `medicita_recepcion`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_confirmar_cita` TO `medicita_recepcion`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_registrar_encuesta` TO `medicita_recepcion`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_registrar_paciente` TO `medicita_recepcion`@`localhost`
-- GRANT `rol_recepcion`@`%` TO `medicita_recepcion`@`localhost`
-- Grants for medicita_medico@localhost
-- GRANT USAGE ON *.* TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`active_ingredients` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`appointment_types` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`branches` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`consulting_rooms` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`diagnoses` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`doctor_specialties` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`doctors` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`emergency_contacts` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`lab_tests` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`medication_active_ingredients` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`medications` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`patient_allergies` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`patient_phones` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`patients` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`services` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`specialties` TO `medicita_medico`@`localhost`
-- GRANT SELECT (`display_name`, `doctor_id`, `id`, `profile`, `username`) ON `medicita_ips`.`users` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`v_my_appointments` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`v_my_encounter_diagnoses` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`v_my_encounter_services` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`v_my_encounters` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`v_my_lab_order_items` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`v_my_lab_orders` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`v_my_lab_results` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`v_my_prescription_items` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`v_my_prescriptions` TO `medicita_medico`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`v_my_vital_signs` TO `medicita_medico`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_agregar_diagnostico` TO `medicita_medico`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_agregar_servicio` TO `medicita_medico`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_ordenar_laboratorio` TO `medicita_medico`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_registrar_alergia` TO `medicita_medico`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_registrar_atencion` TO `medicita_medico`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_registrar_formula` TO `medicita_medico`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_registrar_resultado` TO `medicita_medico`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_registrar_signos` TO `medicita_medico`@`localhost`
-- GRANT `rol_medico`@`%` TO `medicita_medico`@`localhost`
-- Grants for medicita_facturacion@localhost
-- GRANT USAGE ON *.* TO `medicita_facturacion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`insurers` TO `medicita_facturacion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`invoice_items` TO `medicita_facturacion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`invoices` TO `medicita_facturacion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`monthly_production_summary` TO `medicita_facturacion`@`localhost`
-- GRANT SELECT (`first_name`, `id`, `last_name`) ON `medicita_ips`.`patients` TO `medicita_facturacion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`payment_methods` TO `medicita_facturacion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`payments` TO `medicita_facturacion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`plans` TO `medicita_facturacion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`service_rates` TO `medicita_facturacion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`services` TO `medicita_facturacion`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`v_billing_encounters` TO `medicita_facturacion`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_anular_factura` TO `medicita_facturacion`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_facturar_atencion` TO `medicita_facturacion`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_registrar_abono` TO `medicita_facturacion`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_reporte_produccion` TO `medicita_facturacion`@`localhost`
-- GRANT EXECUTE ON FUNCTION `medicita_ips`.`fn_saldo_factura` TO `medicita_facturacion`@`localhost`
-- GRANT `rol_facturacion`@`%` TO `medicita_facturacion`@`localhost`
-- Grants for medicita_auditor@localhost
-- GRANT USAGE ON *.* TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`active_ingredients` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`appointment_status_history` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`appointment_types` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`appointments` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`branches` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`cancellation_reasons` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`consulting_rooms` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`diagnoses` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`doctor_absences` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`doctor_branches` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`doctor_schedules` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`doctor_specialties` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`doctors` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`document_types` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`encounter_diagnoses` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`encounter_services` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`encounters` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`insurers` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`invoice_items` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`invoices` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`lab_order_items` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`lab_orders` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`lab_results` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`lab_tests` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`medication_active_ingredients` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`medications` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`monthly_production_summary` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`patient_affiliations` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`patient_allergies` TO `medicita_auditor`@`localhost`
-- GRANT SELECT (`birth_date`, `first_name`, `id`, `last_name`, `sex`) ON `medicita_ips`.`patients` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`payment_methods` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`payments` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`plans` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`prescription_items` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`prescriptions` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`reminders` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`satisfaction_surveys` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`service_rates` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`services` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`specialties` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`users` TO `medicita_auditor`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`vital_signs` TO `medicita_auditor`@`localhost`
-- GRANT `rol_auditor`@`%` TO `medicita_auditor`@`localhost`
-- Grants for medicita_admin@localhost
-- GRANT USAGE ON *.* TO `medicita_admin`@`localhost`
-- GRANT ALL PRIVILEGES ON `medicita_ips`.* TO `medicita_admin`@`localhost`
-- GRANT `rol_admin_bd`@`%` TO `medicita_admin`@`localhost`
-- result	test
-- PRUEBA_OK	DCL anulación autorizada con motivo
-- result	error_code	message
-- ERROR_ESPERADO_OK	1644	La factura no existe
-- result	error_code	message
-- ERROR_ESPERADO_OK	1644	La factura ya está anulada
-- result	error_code	message
-- ERROR_ESPERADO_OK	1644	El motivo de anulación es obligatorio
-- result	error_code	message
-- ERROR_ESPERADO_OK	1644	No se puede anular una factura con abonos
-- medicita_recepcion | SELECT COUNT(*) FROM patients; | esperado=0 | OK
-- COUNT(*)
-- 40
-- medicita_recepcion | UPDATE appointments SET status='CONFIRMADA' WHERE id=-1; | esperado=1142 | OK
-- ERROR 1142 (42000) at line 1: UPDATE command denied to user 'medicita_recepcion'@'localhost' for table 'appointments'
-- medicita_recepcion | SELECT * FROM diagnoses; | esperado=1142 | OK
-- ERROR 1142 (42000) at line 1: SELECT command denied to user 'medicita_recepcion'@'localhost' for table 'diagnoses'
-- medicita_medico | SELECT COUNT(*) FROM v_my_appointments; | esperado=0 | OK
-- COUNT(*)
-- 18
-- medicita_medico | SELECT * FROM invoices; | esperado=1142 | OK
-- ERROR 1142 (42000) at line 1: SELECT command denied to user 'medicita_medico'@'localhost' for table 'invoices'
-- medicita_medico | SELECT * FROM appointments; | esperado=1142 | OK
-- ERROR 1142 (42000) at line 1: SELECT command denied to user 'medicita_medico'@'localhost' for table 'appointments'
-- medicita_medico | DELETE FROM vital_signs WHERE id=-1; | esperado=1142 | OK
-- ERROR 1142 (42000) at line 1: DELETE command denied to user 'medicita_medico'@'localhost' for table 'vital_signs'
-- medicita_facturacion | SELECT COUNT(*) FROM invoices; | esperado=0 | OK
-- COUNT(*)
-- 120
-- medicita_facturacion | UPDATE invoices SET status='PAGADA' WHERE id=-1; | esperado=1142 | OK
-- ERROR 1142 (42000) at line 1: UPDATE command denied to user 'medicita_facturacion'@'localhost' for table 'invoices'
-- medicita_facturacion | SELECT * FROM encounter_diagnoses; | esperado=1142 | OK
-- ERROR 1142 (42000) at line 1: SELECT command denied to user 'medicita_facturacion'@'localhost' for table 'encounter_diagnoses'
-- medicita_facturacion | CALL sp_assert_actor(1); | esperado=1370 | OK
-- ERROR 1370 (42000) at line 1: execute command denied to user 'medicita_facturacion'@'localhost' for routine 'medicita_ips.sp_assert_actor'
-- medicita_auditor | SELECT id,first_name,last_name FROM patients LIMIT 1; | esperado=0 | OK
-- id	first_name	last_name
-- 1	Paciente 01	Académico
-- medicita_auditor | SELECT document_number FROM patients; | esperado=1143 | OK
-- ERROR 1143 (42000) at line 1: SELECT command denied to user 'medicita_auditor'@'localhost' for column 'document_number' in table 'patients'
-- medicita_auditor | SELECT * FROM patient_phones; | esperado=1142 | OK
-- ERROR 1142 (42000) at line 1: SELECT command denied to user 'medicita_auditor'@'localhost' for table 'patient_phones'
-- medicita_auditor | UPDATE doctors SET is_active=0 WHERE id=-1; | esperado=1142 | OK
-- ERROR 1142 (42000) at line 1: UPDATE command denied to user 'medicita_auditor'@'localhost' for table 'doctors'
-- medicita_admin | SELECT COUNT(*) FROM appointments; | esperado=0 | OK
-- COUNT(*)
-- 177
-- medicita_admin | SELECT * FROM mysql.user; | esperado=1142 | OK
-- ERROR 1142 (42000) at line 1: SELECT command denied to user 'medicita_admin'@'localhost' for table 'user'
