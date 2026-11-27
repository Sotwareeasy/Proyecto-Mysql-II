-- MediCita IPS | 06 Triggers
-- MySQL 8.0.16+ / 8.4 LTS. Datos académicos ficticios.
-- Cinco triggers requeridos, con errores de negocio SIGNAL 45000. Pruebas dentro de transacciones reversibles; no se borran facturas. Evitar INSERT SELECT desde invoices en pagos porque el trigger actualiza invoices: las pruebas materializan valores antes.
USE medicita_ips;
SET SESSION sql_mode='STRICT_TRANS_TABLES,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION';
SET SESSION time_zone='-05:00';
-- T-1: mensaje clínico claro al insertar; CHECK mantiene las mismas reglas si un administrador actualiza.
DROP TRIGGER IF EXISTS trg_vital_signs_before_insert;
DELIMITER $$
CREATE TRIGGER trg_vital_signs_before_insert BEFORE INSERT ON vital_signs
FOR EACH ROW
BEGIN
IF NEW.systolic NOT BETWEEN 60 AND 260 OR NEW.diastolic NOT BETWEEN 30 AND 160 OR NEW.diastolic>=NEW.systolic OR NEW.temperature NOT BETWEEN 30 AND 45 OR NEW.heart_rate NOT BETWEEN 20 AND 250 THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Signos vitales fuera de los rangos permitidos'; END IF;
END$$
DELIMITER ;

-- T-2: conserva trazabilidad incluso si un usuario obtiene DELETE por error. No protege DROP/TRUNCATE del administrador.
DROP TRIGGER IF EXISTS trg_invoices_before_delete;
DELIMITER $$
CREATE TRIGGER trg_invoices_before_delete BEFORE DELETE ON invoices
FOR EACH ROW
BEGIN
SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Las facturas no se borran: anúlela.';
END$$
DELIMITER ;

-- T-3: escribe únicamente en el historial, no vuelve a actualizar appointments; evita error 1442. Valida transiciones.
DROP TRIGGER IF EXISTS trg_appointments_after_update;
DELIMITER $$
CREATE TRIGGER trg_appointments_after_update AFTER UPDATE ON appointments
FOR EACH ROW
BEGIN
IF OLD.status<>NEW.status THEN
 IF NOT((OLD.status='PROGRAMADA' AND NEW.status IN('CONFIRMADA','ATENDIDA','CANCELADA','NO_ASISTIO')) OR (OLD.status='CONFIRMADA' AND NEW.status IN('ATENDIDA','CANCELADA','NO_ASISTIO'))) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Transición de estado de cita no permitida'; END IF;
 IF NEW.status='ATENDIDA' AND NOT EXISTS(SELECT 1 FROM encounters WHERE appointment_id=NEW.id) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La cita requiere una atención registrada'; END IF;
 IF NEW.status='CANCELADA' AND NEW.cancellation_reason_id IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La cancelación requiere un motivo'; END IF;
 INSERT INTO appointment_status_history(appointment_id,previous_status,new_status,changed_at,changed_by,cancellation_reason_id)
 VALUES(NEW.id,OLD.status,NEW.status,NEW.changed_at,NEW.changed_by,NEW.cancellation_reason_id);
 END IF;
END$$
DELIMITER ;

-- T-4: conserva VENCIDA con deuda y prioriza PAGADA al saldar. Lee payments y modifica invoices: no incurre en 1442.
DROP TRIGGER IF EXISTS trg_payments_after_insert;
DELIMITER $$
CREATE TRIGGER trg_payments_after_insert AFTER INSERT ON payments
FOR EACH ROW
BEGIN
DECLARE v_total DECIMAL(12,2); DECLARE v_sum DECIMAL(12,2); DECLARE v_due DECIMAL(12,2); DECLARE v_payer_sum DECIMAL(12,2); DECLARE v_status VARCHAR(15); DECLARE v_issued DATETIME;
 SELECT total,status,issued_at,CASE WHEN NEW.payer='PACIENTE' THEN patient_amount ELSE insurer_amount END INTO v_total,v_status,v_issued,v_due FROM invoices WHERE id=NEW.invoice_id FOR UPDATE;
 IF v_status IN('ANULADA','PAGADA') THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='No se abona una factura anulada o pagada'; END IF;
 IF NEW.paid_at<v_issued THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El pago no puede preceder a la emisión'; END IF;
 SELECT COALESCE(SUM(amount),0),COALESCE(SUM(CASE WHEN payer=NEW.payer THEN amount ELSE 0 END),0) INTO v_sum,v_payer_sum FROM payments WHERE invoice_id=NEW.invoice_id;
 IF v_sum>v_total OR v_payer_sum>v_due THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El abono supera el saldo de la factura o del pagador'; END IF;
 UPDATE invoices SET status=CASE WHEN v_sum=v_total THEN 'PAGADA' WHEN v_status='VENCIDA' OR NEW.paid_at>DATE_ADD(v_issued,INTERVAL 30 DAY) THEN 'VENCIDA' ELSE 'PARCIAL' END WHERE id=NEW.invoice_id;
END$$
DELIMITER ;

-- T-5: revisa todos los componentes del medicamento y bloquea paciente, coordinándose con el registro de alergias.
DROP TRIGGER IF EXISTS trg_prescription_items_before_insert;
DELIMITER $$
CREATE TRIGGER trg_prescription_items_before_insert BEFORE INSERT ON prescription_items
FOR EACH ROW
BEGIN
DECLARE v_patient BIGINT;
 SELECT a.patient_id INTO v_patient FROM prescriptions rx JOIN encounters e ON e.id=rx.encounter_id JOIN appointments a ON a.id=e.appointment_id WHERE rx.id=NEW.prescription_id;
 IF v_patient IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La fórmula no existe'; END IF;
 SELECT id INTO v_patient FROM patients WHERE id=v_patient FOR UPDATE;
 IF NOT EXISTS(SELECT 1 FROM medication_active_ingredients WHERE medication_id=NEW.medication_id) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El medicamento no tiene composición registrada'; END IF;
 IF EXISTS(SELECT 1 FROM medication_active_ingredients mi JOIN patient_allergies pa ON pa.active_ingredient_id=mi.active_ingredient_id WHERE mi.medication_id=NEW.medication_id AND pa.patient_id=v_patient) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Medicamento contraindicado por alergia a un principio activo'; END IF;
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

SET @actor=(SELECT id FROM users WHERE username=SUBSTRING_INDEX(USER(),'@',1));
SET @enc=(SELECT id FROM encounters ORDER BY id LIMIT 1);
SET @invoice=(SELECT id FROM invoices WHERE status='PENDIENTE' ORDER BY id LIMIT 1);
SET @method=(SELECT id FROM payment_methods ORDER BY id LIMIT 1);
-- T1: las pruebas se deshacen; no se altera el expediente de la carga.
START TRANSACTION;
DELETE FROM vital_signs WHERE encounter_id=@enc;
INSERT INTO vital_signs(encounter_id,systolic,diastolic,heart_rate,temperature,weight_kg,height_cm,measured_at) VALUES(@enc,120,80,70,36.5,70,170,'2026-11-30 10:00:00');
CALL sp_test_assert((SELECT COUNT(*)=1 FROM vital_signs WHERE encounter_id=@enc),'T1 acepta signos posibles');
ROLLBACK;
-- ⚠️ ESPERADO: ERROR 1644 T1 presión imposible
CALL sp_test_expect('INSERT INTO vital_signs(encounter_id,systolic,diastolic,heart_rate,temperature,weight_kg,height_cm,measured_at) VALUES(@enc,1200,80,70,36.5,70,170,''2026-11-30 10:00:00'')',1644);
-- ⚠️ ESPERADO: ERROR 1644 T2 impide borrar factura
CALL sp_test_expect('DELETE FROM invoices WHERE id=@invoice',1644);
CALL sp_test_assert((SELECT COUNT(*)=1 FROM invoices WHERE id=@invoice),'T2 factura conservada');
SET @appt=(SELECT id FROM appointments WHERE status='PROGRAMADA' AND starts_at>='2026-12-01' LIMIT 1);
SET @hist=(SELECT COUNT(*) FROM appointment_status_history WHERE appointment_id=@appt);
START TRANSACTION;
UPDATE appointments SET status='CONFIRMADA',changed_by=@actor,changed_at='2026-11-30 16:00:00' WHERE id=@appt;
CALL sp_test_assert((SELECT COUNT(*)=@hist+1 FROM appointment_status_history WHERE appointment_id=@appt),'T3 registra un cambio');
UPDATE appointments SET changed_at='2026-11-30 16:01:00' WHERE id=@appt;
CALL sp_test_assert((SELECT COUNT(*)=@hist+1 FROM appointment_status_history WHERE appointment_id=@appt),'T3 no duplica si no cambia el estado');
ROLLBACK;
SET @terminal=(SELECT id FROM appointments WHERE status='ATENDIDA' LIMIT 1);
-- ⚠️ ESPERADO: ERROR 1644 T3 transición terminal inválida
CALL sp_test_expect('UPDATE appointments SET status=''PROGRAMADA'' WHERE id=@terminal',1644);
START TRANSACTION;
SET @part=(SELECT patient_amount/2 FROM invoices WHERE id=@invoice);
SET @date=(SELECT DATE_ADD(issued_at,INTERVAL 1 HOUR) FROM invoices WHERE id=@invoice);
INSERT INTO payments(invoice_id,payment_method_id,payer,amount,paid_at,reference) VALUES(@invoice,@method,'PACIENTE',@part,@date,'TEST-T4-PART');
CALL sp_test_assert((SELECT status='PARCIAL' FROM invoices WHERE id=@invoice),'T4 abono parcial cambia estado');
SET @rest=(SELECT patient_amount-@part FROM invoices WHERE id=@invoice);
INSERT INTO payments(invoice_id,payment_method_id,payer,amount,paid_at,reference) VALUES(@invoice,@method,'PACIENTE',@rest,@date,'TEST-T4-REST');
SET @ins_due=(SELECT insurer_amount FROM invoices WHERE id=@invoice);
INSERT INTO payments(invoice_id,payment_method_id,payer,amount,paid_at,reference) VALUES(@invoice,@method,'ASEGURADORA',@ins_due,@date,'TEST-T4-INS');
CALL sp_test_assert((SELECT status='PAGADA' FROM invoices WHERE id=@invoice),'T4 pago completo cambia estado');
ROLLBACK;
START TRANSACTION;
UPDATE invoices SET status='VENCIDA' WHERE id=@invoice;
INSERT INTO payments(invoice_id,payment_method_id,payer,amount,paid_at,reference) VALUES(@invoice,@method,'PACIENTE',1,'2026-11-30 18:00:00','TEST-T4-VENCIDA');
CALL sp_test_assert((SELECT status='VENCIDA' FROM invoices WHERE id=@invoice),'T4 conserva vencimiento con saldo');
ROLLBACK;
-- ⚠️ ESPERADO: ERROR 1644 T4 sobrepago rechazado
CALL sp_test_expect('INSERT INTO payments(invoice_id,payment_method_id,payer,amount,paid_at,reference) VALUES(@invoice,@method,''PACIENTE'',99999999,''2026-11-30 18:00:00'',''TEST-OVERPAY'')',1644);
SET @rx=(SELECT rx.id FROM prescriptions rx JOIN encounters e ON e.id=rx.encounter_id JOIN appointments a ON a.id=e.appointment_id JOIN patients p ON p.id=a.patient_id WHERE p.document_number='P01' LIMIT 1);
SET @allergen_med=(SELECT id FROM medications WHERE code='FAR01');
SET @safe_med=(SELECT id FROM medications WHERE code='FAR05');
START TRANSACTION;
INSERT INTO prescription_items(prescription_id,medication_id,dose,frequency,days) VALUES(@rx,@safe_med,'Una unidad','Cada día',3);
CALL sp_test_assert((SELECT COUNT(*)=1 FROM prescription_items WHERE prescription_id=@rx AND medication_id=@safe_med),'T5 acepta medicamento sin alergia');
ROLLBACK;
-- ⚠️ ESPERADO: ERROR 1644 T5 alergia a componente
CALL sp_test_expect('INSERT INTO prescription_items(prescription_id,medication_id,dose,frequency,days) VALUES(@rx,@allergen_med,''Una unidad'',''Cada día'',3)',1644);
-- Medicamento compuesto: se demuestra rechazo por su SEGUNDO ingrediente.
START TRANSACTION;
SET @patient=(SELECT id FROM patients WHERE document_number='P01');
SET @caffeine=(SELECT id FROM active_ingredients WHERE code='PA10');
SET @combo=(SELECT id FROM medications WHERE code='COMBO');
INSERT INTO patient_allergies(patient_id,active_ingredient_id,recorded_at,notes) VALUES(@patient,@caffeine,'2026-11-30 12:00:00','Prueba segundo componente');
-- ⚠️ ESPERADO: ERROR 1644 T5 alergia al segundo ingrediente
CALL sp_test_expect('INSERT INTO prescription_items(prescription_id,medication_id,dose,frequency,days) VALUES(@rx,@combo,''Una unidad'',''Cada día'',3)',1644);
ROLLBACK;
CALL sp_test_assert((SELECT COUNT(*)=5 FROM information_schema.triggers WHERE trigger_schema='medicita_ips'),'Exactamente cinco triggers funcionales');

DROP PROCEDURE IF EXISTS sp_test_expect;
DROP PROCEDURE IF EXISTS sp_test_assert;
