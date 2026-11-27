-- MediCita IPS | 05 Procedimientos
-- MySQL 8.0.16+ / 8.4 LTS. Datos académicos ficticios.
-- Cinco procedimientos obligatorios P1-P5 y apoyos explícitos para proteger escrituras sin añadir triggers. Los roles operativos reciben EXECUTE selectivo, no DML directo. Cada rutina transaccional es una operación completa: no llamarla dentro de una transacción externa.
USE medicita_ips;
SET SESSION sql_mode='STRICT_TRANS_TABLES,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION';
SET SESSION time_zone='-05:00';

-- Vincular al instalador con perfil administrador para pruebas y operaciones de mantenimiento.
INSERT INTO users(username,display_name,profile) SELECT SUBSTRING_INDEX(USER(),'@',1),'Instalador de la base','ADMIN' WHERE NOT EXISTS(SELECT 1 FROM users WHERE username=SUBSTRING_INDEX(USER(),'@',1));
-- Apoyo privado: impide atribuir operaciones a otro usuario. Sin GRANT EXECUTE para roles operativos.
DROP PROCEDURE IF EXISTS sp_assert_actor;
DELIMITER $$
CREATE PROCEDURE sp_assert_actor(IN p_responsable BIGINT)
SQL SECURITY DEFINER
READS SQL DATA
BEGIN
IF NOT EXISTS(SELECT 1 FROM users WHERE id=p_responsable) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Responsable inexistente'; END IF;
 IF NOT EXISTS(SELECT 1 FROM users WHERE username=SUBSTRING_INDEX(USER(),'@',1) AND profile='ADMIN')
 AND NOT EXISTS(SELECT 1 FROM users WHERE id=p_responsable AND username=SUBSTRING_INDEX(USER(),'@',1)) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El responsable no corresponde al usuario conectado'; END IF;
END$$
DELIMITER ;

-- Apoyo privado: cada médico escribe solamente sobre sus atenciones.
DROP PROCEDURE IF EXISTS sp_assert_doctor;
DELIMITER $$
CREATE PROCEDURE sp_assert_doctor(IN p_encounter BIGINT)
SQL SECURITY DEFINER
READS SQL DATA
BEGIN
IF NOT EXISTS(SELECT 1 FROM encounters WHERE id=p_encounter) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La atención no existe'; END IF;
 IF NOT EXISTS(SELECT 1 FROM users WHERE username=SUBSTRING_INDEX(USER(),'@',1) AND profile='ADMIN')
 AND NOT EXISTS(SELECT 1 FROM encounters e JOIN appointments a ON a.id=e.appointment_id JOIN users u ON u.doctor_id=a.doctor_id WHERE e.id=p_encounter AND u.username=SUBSTRING_INDEX(USER(),'@',1) AND u.profile='MEDICO') THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La atención no pertenece al médico conectado'; END IF;
END$$
DELIMITER ;

-- P-1 obligatorio: paciente y teléfono principal se confirman juntos. UNIQUE resuelve también altas concurrentes.
DROP PROCEDURE IF EXISTS sp_registrar_paciente;
DELIMITER $$
CREATE PROCEDURE sp_registrar_paciente(IN p_tipo_documento BIGINT,IN p_documento VARCHAR(30),IN p_nombres VARCHAR(80),IN p_apellidos VARCHAR(80),IN p_nacimiento DATE,IN p_sexo VARCHAR(20),IN p_direccion VARCHAR(180),IN p_ciudad VARCHAR(80),IN p_correo VARCHAR(150),IN p_telefono VARCHAR(25),OUT p_paciente_id BIGINT)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 SET p_paciente_id=NULL;
 IF p_documento IS NULL OR TRIM(p_documento)='' OR p_telefono IS NULL OR TRIM(p_telefono)='' THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Documento y teléfono principal son obligatorios'; END IF;
 IF p_nacimiento IS NULL OR p_nacimiento>CURRENT_DATE() THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Fecha de nacimiento inválida'; END IF;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 IF EXISTS(SELECT 1 FROM patients WHERE document_type_id=p_tipo_documento AND document_number=p_documento) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Documento repetido para el mismo tipo'; END IF;
 INSERT INTO patients(document_type_id,document_number,first_name,last_name,birth_date,sex,address,city,email) VALUES(p_tipo_documento,p_documento,p_nombres,p_apellidos,p_nacimiento,p_sexo,p_direccion,p_ciudad,NULLIF(TRIM(p_correo),''));
 SET p_paciente_id=LAST_INSERT_ID();
 INSERT INTO patient_phones(patient_id,phone_number,is_primary) VALUES(p_paciente_id,p_telefono,TRUE);
 COMMIT;
END$$
DELIMITER ;

-- P-2 obligatorio: bloquear la cita evita cancelar y atender simultáneamente. T-3 escribe la auditoría.
DROP PROCEDURE IF EXISTS sp_cancelar_cita;
DELIMITER $$
CREATE PROCEDURE sp_cancelar_cita(IN p_cita BIGINT,IN p_motivo BIGINT,IN p_responsable BIGINT,IN p_fecha DATETIME)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE v_status VARCHAR(20); DECLARE v_changed DATETIME; DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 CALL sp_assert_actor(p_responsable);
 IF p_motivo IS NULL OR NOT EXISTS(SELECT 1 FROM cancellation_reasons WHERE id=p_motivo) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Motivo de cancelación obligatorio y existente'; END IF;
 IF p_fecha IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Fecha de cancelación obligatoria'; END IF;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 SELECT status,changed_at INTO v_status,v_changed FROM appointments WHERE id=p_cita FOR UPDATE;
 IF v_status IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La cita no existe'; END IF;
 IF v_status NOT IN('PROGRAMADA','CONFIRMADA') THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Solo se cancelan citas programadas o confirmadas'; END IF;
 IF p_fecha<v_changed THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La fecha de cambio no puede retroceder'; END IF;
 UPDATE appointments SET status='CANCELADA',cancellation_reason_id=p_motivo,changed_by=p_responsable,changed_at=p_fecha WHERE id=p_cita;
 COMMIT;
END$$
DELIMITER ;

-- P-3 obligatorio: valida especialidad, sede, horario concreto y recursos. Bloqueos de filas padre evitan doble reserva concurrente.
DROP PROCEDURE IF EXISTS sp_agendar_cita;
DELIMITER $$
CREATE PROCEDURE sp_agendar_cita(IN p_paciente BIGINT,IN p_medico BIGINT,IN p_especialidad BIGINT,IN p_consultorio BIGINT,IN p_tipo_cita BIGINT,IN p_inicio DATETIME,IN p_responsable BIGINT,OUT p_cita_id BIGINT)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE v_doctor BIGINT; DECLARE v_branch BIGINT; DECLARE v_duration INT; DECLARE v_end DATETIME; DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 SET p_cita_id=NULL; CALL sp_assert_actor(p_responsable);
 IF p_inicio IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Fecha y hora de cita obligatorias'; END IF;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 -- Orden fijo: médico y después consultorio. El lock serializa incluso cuando no hay citas previas.
 SELECT id INTO v_doctor FROM doctors WHERE id=p_medico AND is_active FOR UPDATE;
 IF v_doctor IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Médico inexistente o inactivo'; END IF;
 SELECT branch_id INTO v_branch FROM consulting_rooms WHERE id=p_consultorio FOR UPDATE;
 IF v_branch IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El consultorio no existe'; END IF;
 IF NOT EXISTS(SELECT 1 FROM patients WHERE id=p_paciente) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El paciente no existe'; END IF;
 IF NOT EXISTS(SELECT 1 FROM doctor_specialties WHERE doctor_id=p_medico AND specialty_id=p_especialidad) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El médico no tiene la especialidad solicitada'; END IF;
 IF NOT EXISTS(SELECT 1 FROM doctor_branches WHERE doctor_id=p_medico AND branch_id=v_branch) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El médico no atiende en la sede del consultorio'; END IF;
 SELECT duration_minutes INTO v_duration FROM appointment_types WHERE id=p_tipo_cita;
 IF v_duration IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El tipo de cita no existe'; END IF;
 SET v_end=DATE_ADD(p_inicio,INTERVAL v_duration MINUTE);
 IF fn_medico_disponible(p_medico,p_inicio,v_duration)=0 THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Médico no disponible: horario, novedad o cruce de citas'; END IF;
 IF NOT EXISTS(SELECT 1 FROM doctor_schedules WHERE doctor_id=p_medico AND consulting_room_id=p_consultorio AND weekday=WEEKDAY(p_inicio) AND start_time<=TIME(p_inicio) AND end_time>=TIME(v_end)) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El horario no corresponde al consultorio solicitado'; END IF;
 IF EXISTS(SELECT 1 FROM appointments WHERE consulting_room_id=p_consultorio AND status<>'CANCELADA' AND starts_at<v_end AND ends_at>p_inicio) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El consultorio está ocupado en ese intervalo'; END IF;
 INSERT INTO appointments(patient_id,doctor_id,specialty_id,consulting_room_id,appointment_type_id,starts_at,duration_minutes,status,changed_by,changed_at)
 VALUES(p_paciente,p_medico,p_especialidad,p_consultorio,p_tipo_cita,p_inicio,v_duration,'PROGRAMADA',p_responsable,CURRENT_TIMESTAMP());
 SET p_cita_id=LAST_INSERT_ID();
 INSERT INTO appointment_status_history(appointment_id,previous_status,new_status,changed_at,changed_by) VALUES(p_cita_id,NULL,'PROGRAMADA',CURRENT_TIMESTAMP(),p_responsable);
 COMMIT;
END$$
DELIMITER ;

-- P-4 obligatorio: transacción indivisible, cobertura histórica y precios congelados; suma y detalle nacen de la misma tabla temporal.
DROP PROCEDURE IF EXISTS sp_facturar_atencion;
DELIMITER $$
CREATE PROCEDURE sp_facturar_atencion(IN p_atencion BIGINT,IN p_fecha DATETIME,OUT p_factura_id BIGINT)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE v_date DATE; DECLARE v_attended DATETIME; DECLARE v_patient BIGINT; DECLARE v_plan BIGINT; DECLARE v_insurer BIGINT DEFAULT NULL;
 DECLARE v_count INT; DECLARE v_copay DECIMAL(5,2); DECLARE v_total DECIMAL(12,2); DECLARE v_patient_amount DECIMAL(12,2);
 DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; DROP TEMPORARY TABLE IF EXISTS tmp_invoice_lines; SET p_factura_id=NULL; RESIGNAL; END;
 SET p_factura_id=NULL;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 SELECT e.attended_at,a.patient_id INTO v_attended,v_patient FROM encounters e JOIN appointments a ON a.id=e.appointment_id WHERE e.id=p_atencion FOR UPDATE;
 IF v_attended IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La atención no existe'; END IF;
 IF p_fecha IS NULL OR p_fecha<v_attended THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La emisión no puede preceder a la atención'; END IF;
 SET v_date=DATE(v_attended);
 -- El bloqueo de paciente coordina cambios de afiliación con la facturación.
 SELECT id INTO v_patient FROM patients WHERE id=v_patient FOR UPDATE;
 IF EXISTS(SELECT 1 FROM invoices WHERE encounter_id=p_atencion) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La atención ya tiene una factura, incluso si está anulada'; END IF;
 SELECT COUNT(*),MAX(plan_id),MAX(insurer_id) INTO v_count,v_plan,v_insurer FROM patient_affiliations WHERE patient_id=v_patient AND start_date<=v_date AND (end_date IS NULL OR end_date>=v_date);
 IF v_count>1 THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Afiliaciones superpuestas en la fecha de atención'; END IF;
 IF v_count=0 THEN SELECT id INTO v_plan FROM plans WHERE code='PARTICULAR'; SET v_insurer=NULL; END IF;
 -- El mismo bloqueo de plan se usa al cambiar tarifas; materializar congela los precios de toda la factura.
 SELECT id,copay_percent INTO v_plan,v_copay FROM plans WHERE id=v_plan FOR UPDATE;
 DROP TEMPORARY TABLE IF EXISTS tmp_invoice_lines;
 CREATE TEMPORARY TABLE tmp_invoice_lines(service_id BIGINT PRIMARY KEY,quantity INT,unit_price DECIMAL(12,2));
 INSERT INTO tmp_invoice_lines(service_id,quantity,unit_price) SELECT service_id,quantity,fn_tarifa_vigente(service_id,v_plan,v_date) FROM encounter_services WHERE encounter_id=p_atencion;
 SELECT COUNT(*),SUM(quantity*unit_price) INTO v_count,v_total FROM tmp_invoice_lines;
 IF v_count=0 THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La atención no tiene servicios para facturar'; END IF;
 SET v_patient_amount=ROUND(v_total*v_copay/100,2);
 INSERT INTO invoices(encounter_id,insurer_id,plan_id,issued_at,total,copay_percent,patient_amount,insurer_amount,status)
 VALUES(p_atencion,v_insurer,v_plan,p_fecha,v_total,v_copay,v_patient_amount,v_total-v_patient_amount,'PENDIENTE');
 SET p_factura_id=LAST_INSERT_ID();
 INSERT INTO invoice_items(invoice_id,service_id,quantity,unit_price) SELECT p_factura_id,service_id,quantity,unit_price FROM tmp_invoice_lines;
 DROP TEMPORARY TABLE tmp_invoice_lines;
 COMMIT;
END$$
DELIMITER ;

-- P-5 obligatorio: cursor didáctico y tabla TEMPORARY de sesión, que no agrega una tabla permanente al modelo. Incluye médicos sin producción.
DROP PROCEDURE IF EXISTS sp_reporte_produccion;
DELIMITER $$
CREATE PROCEDURE sp_reporte_produccion(IN p_desde DATE,IN p_hasta DATE)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE v_done BOOLEAN DEFAULT FALSE; DECLARE v_doctor BIGINT; DECLARE v_name VARCHAR(170); DECLARE v_count INT; DECLARE v_total DECIMAL(12,2);
 DECLARE v_cursor CURSOR FOR SELECT id,CONCAT(first_name,' ',last_name) FROM doctors ORDER BY id;
 DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done=TRUE;
 IF p_desde IS NULL OR p_hasta IS NULL OR p_hasta<p_desde THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Rango de fechas inválido'; END IF;
 DROP TEMPORARY TABLE IF EXISTS tmp_production;
 CREATE TEMPORARY TABLE tmp_production(doctor_id BIGINT PRIMARY KEY,doctor_name VARCHAR(170),encounter_count INT,billed_total DECIMAL(12,2),average_per_encounter DECIMAL(12,2));
 OPEN v_cursor;
 read_loop: LOOP
 FETCH v_cursor INTO v_doctor,v_name;
 IF v_done THEN LEAVE read_loop; END IF;
 SELECT COUNT(e.id),COALESCE(SUM(CASE WHEN i.status<>'ANULADA' THEN i.total ELSE 0 END),0) INTO v_count,v_total FROM encounters e JOIN appointments a ON a.id=e.appointment_id LEFT JOIN invoices i ON i.encounter_id=e.id WHERE a.doctor_id=v_doctor AND e.attended_at>=p_desde AND e.attended_at<DATE_ADD(p_hasta,INTERVAL 1 DAY);
 INSERT INTO tmp_production(doctor_id,doctor_name,encounter_count,billed_total,average_per_encounter) VALUES(v_doctor,v_name,v_count,v_total,COALESCE(ROUND(v_total/NULLIF(v_count,0),2),0));
 END LOOP;
 CLOSE v_cursor;
 SELECT doctor_id,doctor_name AS medico,encounter_count AS atenciones,billed_total AS valor_facturado,average_per_encounter AS promedio_por_atencion FROM tmp_production ORDER BY doctor_id;
 DROP TEMPORARY TABLE tmp_production;
END$$
DELIMITER ;

-- Apoyo: transición PROGRAMADA a CONFIRMADA sin UPDATE directo del rol recepción.
DROP PROCEDURE IF EXISTS sp_confirmar_cita;
DELIMITER $$
CREATE PROCEDURE sp_confirmar_cita(IN p_cita BIGINT,IN p_responsable BIGINT,IN p_fecha DATETIME)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE v_status VARCHAR(20); DECLARE v_changed DATETIME; DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 CALL sp_assert_actor(p_responsable); SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 SELECT status,changed_at INTO v_status,v_changed FROM appointments WHERE id=p_cita FOR UPDATE;
 IF v_status IS NULL OR v_status<>'PROGRAMADA' THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Solo se confirma una cita programada existente'; END IF;
 IF p_fecha IS NULL OR p_fecha<v_changed THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Fecha de confirmación inválida'; END IF;
 UPDATE appointments SET status='CONFIRMADA',changed_at=p_fecha,changed_by=p_responsable WHERE id=p_cita;
 COMMIT;
END$$
DELIMITER ;

-- Apoyo clínico: garantiza mínimo un diagnóstico principal y un servicio en la misma transacción.
DROP PROCEDURE IF EXISTS sp_registrar_atencion;
DELIMITER $$
CREATE PROCEDURE sp_registrar_atencion(IN p_cita BIGINT,IN p_fecha DATETIME,IN p_diagnostico BIGINT,IN p_servicio BIGINT,IN p_notas TEXT,IN p_responsable BIGINT,OUT p_atencion BIGINT)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE v_status VARCHAR(20); DECLARE v_start DATETIME; DECLARE v_doc BIGINT; DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 CALL sp_assert_actor(p_responsable); SET p_atencion=NULL; SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 SELECT status,starts_at,doctor_id INTO v_status,v_start,v_doc FROM appointments WHERE id=p_cita FOR UPDATE;
 IF v_status IS NULL OR v_status NOT IN('PROGRAMADA','CONFIRMADA') THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Solo se atienden citas programadas o confirmadas'; END IF;
 IF NOT EXISTS(SELECT 1 FROM users WHERE username=SUBSTRING_INDEX(USER(),'@',1) AND (profile='ADMIN' OR (profile='MEDICO' AND doctor_id=v_doc))) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El médico no puede atender una cita ajena'; END IF;
 IF p_fecha IS NULL OR p_fecha<v_start OR DATE(p_fecha)<>DATE(v_start) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La atención debe ocurrir el día de la cita y no antes de su inicio'; END IF;
 IF NOT EXISTS(SELECT 1 FROM diagnoses WHERE id=p_diagnostico) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Diagnóstico principal obligatorio'; END IF;
 IF NOT EXISTS(SELECT 1 FROM services WHERE id=p_servicio AND is_active) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Servicio inicial obligatorio y activo'; END IF;
 INSERT INTO encounters(appointment_id,attended_at,notes) VALUES(p_cita,p_fecha,p_notas);
 SET p_atencion=LAST_INSERT_ID();
 INSERT INTO encounter_diagnoses(encounter_id,diagnosis_id,is_primary) VALUES(p_atencion,p_diagnostico,TRUE);
 INSERT INTO encounter_services(encounter_id,service_id,quantity) VALUES(p_atencion,p_servicio,1);
 UPDATE appointments SET status='ATENDIDA',changed_by=p_responsable,changed_at=p_fecha WHERE id=p_cita;
 COMMIT;
END$$
DELIMITER ;

-- Apoyo clínico: acceso controlado; CHECK y T-1 verifican plausibilidad.
DROP PROCEDURE IF EXISTS sp_registrar_signos;
DELIMITER $$
CREATE PROCEDURE sp_registrar_signos(IN p_atencion BIGINT,IN p_sistolica SMALLINT,IN p_diastolica SMALLINT,IN p_frecuencia SMALLINT,IN p_temperatura DECIMAL(4,1),IN p_peso DECIMAL(6,2),IN p_talla DECIMAL(5,2),IN p_fecha DATETIME)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
CALL sp_assert_doctor(p_atencion);
 IF p_fecha IS NULL OR p_fecha<(SELECT attended_at FROM encounters WHERE id=p_atencion) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Fecha de toma anterior a la atención'; END IF;
 INSERT INTO vital_signs(encounter_id,systolic,diastolic,heart_rate,temperature,weight_kg,height_cm,measured_at) VALUES(p_atencion,p_sistolica,p_diastolica,p_frecuencia,p_temperatura,p_peso,p_talla,p_fecha);
END$$
DELIMITER ;

-- Apoyo clínico: agrega diagnósticos secundarios sin retirar el principal ni duplicarlos.
DROP PROCEDURE IF EXISTS sp_agregar_diagnostico;
DELIMITER $$
CREATE PROCEDURE sp_agregar_diagnostico(IN p_atencion BIGINT,IN p_diagnostico BIGINT)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
CALL sp_assert_doctor(p_atencion);
 INSERT INTO encounter_diagnoses(encounter_id,diagnosis_id,is_primary) VALUES(p_atencion,p_diagnostico,FALSE);
END$$
DELIMITER ;

-- Apoyo clínico: bloquea atención igual que facturar; congela sus servicios una vez emitida la factura.
DROP PROCEDURE IF EXISTS sp_agregar_servicio;
DELIMITER $$
CREATE PROCEDURE sp_agregar_servicio(IN p_atencion BIGINT,IN p_servicio BIGINT,IN p_cantidad INT)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE v_id BIGINT; DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 CALL sp_assert_doctor(p_atencion); SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 SELECT id INTO v_id FROM encounters WHERE id=p_atencion FOR UPDATE;
 IF EXISTS(SELECT 1 FROM invoices WHERE encounter_id=p_atencion) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='No se modifican servicios de una atención ya facturada'; END IF;
 INSERT INTO encounter_services(encounter_id,service_id,quantity) VALUES(p_atencion,p_servicio,p_cantidad);
 COMMIT;
END$$
DELIMITER ;

-- Apoyo clínico: JSON transporta una lista, pero se almacena normalizada. Cabecera y todos los ítems se confirman juntos.
DROP PROCEDURE IF EXISTS sp_registrar_formula;
DELIMITER $$
CREATE PROCEDURE sp_registrar_formula(IN p_atencion BIGINT,IN p_fecha DATETIME,IN p_items JSON,OUT p_formula BIGINT)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE v_patient BIGINT; DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 CALL sp_assert_doctor(p_atencion); SET p_formula=NULL;
 IF p_items IS NULL OR JSON_TYPE(p_items)<>'ARRAY' OR JSON_LENGTH(p_items)=0 THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La fórmula debe contener medicamentos'; END IF;
 IF p_fecha IS NULL OR p_fecha<(SELECT attended_at FROM encounters WHERE id=p_atencion) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Fecha de fórmula anterior a la atención'; END IF;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 SELECT a.patient_id INTO v_patient FROM appointments a JOIN encounters e ON e.appointment_id=a.id WHERE e.id=p_atencion;
 SELECT id INTO v_patient FROM patients WHERE id=v_patient FOR UPDATE;
 IF EXISTS(SELECT 1 FROM JSON_TABLE(p_items,'$[*]' COLUMNS(medication_id BIGINT PATH '$.medication_id')) j WHERE NOT EXISTS(SELECT 1 FROM medication_active_ingredients mi WHERE mi.medication_id=j.medication_id)) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Medicamento sin composición registrada'; END IF;
 -- Doble defensa: validación transaccional para carga previa a T-5 y trigger obligatorio para INSERT directo.
 IF EXISTS(SELECT 1 FROM JSON_TABLE(p_items,'$[*]' COLUMNS(medication_id BIGINT PATH '$.medication_id')) j JOIN medication_active_ingredients mi ON mi.medication_id=j.medication_id JOIN patient_allergies pa ON pa.active_ingredient_id=mi.active_ingredient_id WHERE pa.patient_id=v_patient) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Medicamento contraindicado por alergia a un principio activo'; END IF;
 INSERT INTO prescriptions(encounter_id,issued_at) VALUES(p_atencion,p_fecha);
 SET p_formula=LAST_INSERT_ID();
 INSERT INTO prescription_items(prescription_id,medication_id,dose,frequency,days)
 SELECT p_formula,j.medication_id,j.dose,j.frequency,j.days FROM JSON_TABLE(p_items,'$[*]' COLUMNS(medication_id BIGINT PATH '$.medication_id' ERROR ON EMPTY,dose VARCHAR(80) PATH '$.dose' ERROR ON EMPTY,frequency VARCHAR(80) PATH '$.frequency' ERROR ON EMPTY,days INT PATH '$.days' ERROR ON EMPTY)) j;
 COMMIT;
END$$
DELIMITER ;

-- Apoyo clínico: mismo bloqueo de paciente que al formular. Una alergia nueva se registra aunque existan recetas históricas.
DROP PROCEDURE IF EXISTS sp_registrar_alergia;
DELIMITER $$
CREATE PROCEDURE sp_registrar_alergia(IN p_paciente BIGINT,IN p_principio BIGINT,IN p_fecha DATETIME,IN p_notas VARCHAR(250))
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE v_patient BIGINT; DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 IF p_fecha IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Fecha de alergia obligatoria'; END IF;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 SELECT id INTO v_patient FROM patients WHERE id=p_paciente FOR UPDATE;
 IF v_patient IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Paciente inexistente'; END IF;
 INSERT INTO patient_allergies(patient_id,active_ingredient_id,recorded_at,notes) VALUES(p_paciente,p_principio,p_fecha,p_notas);
 COMMIT;
END$$
DELIMITER ;

-- Apoyo clínico: orden y detalle atómicos sin almacenar listas en una columna.
DROP PROCEDURE IF EXISTS sp_ordenar_laboratorio;
DELIMITER $$
CREATE PROCEDURE sp_ordenar_laboratorio(IN p_atencion BIGINT,IN p_fecha DATETIME,IN p_examenes JSON,OUT p_orden BIGINT)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 CALL sp_assert_doctor(p_atencion); SET p_orden=NULL;
 IF p_examenes IS NULL OR JSON_TYPE(p_examenes)<>'ARRAY' OR JSON_LENGTH(p_examenes)=0 THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La orden debe contener exámenes'; END IF;
 IF p_fecha IS NULL OR p_fecha<(SELECT attended_at FROM encounters WHERE id=p_atencion) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Fecha de orden anterior a la atención'; END IF;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 INSERT INTO lab_orders(encounter_id,ordered_at) VALUES(p_atencion,p_fecha); SET p_orden=LAST_INSERT_ID();
 INSERT INTO lab_order_items(lab_order_id,lab_test_id) SELECT p_orden,j.test_id FROM JSON_TABLE(p_examenes,'$[*]' COLUMNS(test_id BIGINT PATH '$' ERROR ON EMPTY)) j;
 COMMIT;
END$$
DELIMITER ;

-- Apoyo clínico: congela rango y unidad aplicados; is_abnormal se calcula automáticamente.
DROP PROCEDURE IF EXISTS sp_registrar_resultado;
DELIMITER $$
CREATE PROCEDURE sp_registrar_resultado(IN p_item BIGINT,IN p_valor DECIMAL(12,4),IN p_fecha DATETIME)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE v_enc BIGINT; DECLARE v_ordered DATETIME;
 SELECT o.encounter_id,o.ordered_at INTO v_enc,v_ordered FROM lab_order_items oi JOIN lab_orders o ON o.id=oi.lab_order_id WHERE oi.id=p_item;
 CALL sp_assert_doctor(v_enc);
 IF p_fecha IS NULL OR p_fecha<v_ordered THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El resultado no puede preceder a la orden'; END IF;
 INSERT INTO lab_results(lab_order_item_id,result_value,unit,reference_min,reference_max,resulted_at) SELECT oi.id,p_valor,t.unit,t.reference_min,t.reference_max,p_fecha FROM lab_order_items oi JOIN lab_tests t ON t.id=oi.lab_test_id WHERE oi.id=p_item;
END$$
DELIMITER ;

-- Apoyo: combina validación de estado con UNIQUE y CHECK de la encuesta.
DROP PROCEDURE IF EXISTS sp_registrar_encuesta;
DELIMITER $$
CREATE PROCEDURE sp_registrar_encuesta(IN p_cita BIGINT,IN p_calificacion TINYINT,IN p_comentario VARCHAR(500),IN p_fecha DATETIME)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE v_status VARCHAR(20); DECLARE v_start DATETIME; DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 SELECT status,starts_at INTO v_status,v_start FROM appointments WHERE id=p_cita FOR UPDATE;
 IF v_status IS NULL OR v_status<>'ATENDIDA' THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Solo se encuestan citas atendidas'; END IF;
 IF p_fecha IS NULL OR p_fecha<(SELECT attended_at FROM encounters WHERE appointment_id=p_cita) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La encuesta no puede preceder a la atención'; END IF;
 INSERT INTO satisfaction_surveys(appointment_id,rating,comment,answered_at) VALUES(p_cita,p_calificacion,p_comentario,p_fecha);
 COMMIT;
END$$
DELIMITER ;

-- Apoyo financiero: serializa pagos y anulación por factura; bloquea sobrepagos por pagador. T-4 determina el estado.
DROP PROCEDURE IF EXISTS sp_registrar_abono;
DELIMITER $$
CREATE PROCEDURE sp_registrar_abono(IN p_factura BIGINT,IN p_medio BIGINT,IN p_pagador VARCHAR(15),IN p_monto DECIMAL(12,2),IN p_fecha DATETIME,IN p_referencia VARCHAR(80))
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE v_status VARCHAR(15); DECLARE v_issued DATETIME; DECLARE v_due DECIMAL(12,2); DECLARE v_paid DECIMAL(12,2); DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 IF p_monto IS NULL OR p_monto<=0 THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El abono debe ser mayor que cero'; END IF;
 IF p_pagador IS NULL OR p_pagador NOT IN('PACIENTE','ASEGURADORA') THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Pagador inválido'; END IF;
 IF p_referencia IS NULL OR TRIM(p_referencia)='' THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Referencia de pago obligatoria'; END IF;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 SELECT status,issued_at,CASE WHEN p_pagador='PACIENTE' THEN patient_amount ELSE insurer_amount END INTO v_status,v_issued,v_due FROM invoices WHERE id=p_factura FOR UPDATE;
 IF v_status IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La factura no existe'; END IF;
 IF v_status IN('ANULADA','PAGADA') THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='No se abona una factura anulada o pagada'; END IF;
 IF p_fecha IS NULL OR p_fecha<v_issued THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El pago no puede preceder a la emisión'; END IF;
 IF EXISTS(SELECT 1 FROM payments WHERE invoice_id=p_factura AND paid_at>p_fecha) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Los abonos deben registrarse en orden cronológico'; END IF;
 SELECT COALESCE(SUM(amount),0) INTO v_paid FROM payments WHERE invoice_id=p_factura AND payer=p_pagador;
 IF p_monto>v_due-v_paid THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El abono supera el saldo pendiente del pagador'; END IF;
 INSERT INTO payments(invoice_id,payment_method_id,payer,amount,paid_at,reference) VALUES(p_factura,p_medio,p_pagador,p_monto,p_fecha,p_referencia);
 COMMIT;
END$$
DELIMITER ;

-- Apoyo administrativo: intervalos inclusivos; bloqueo del paciente serializa afiliación y facturación.
DROP PROCEDURE IF EXISTS sp_registrar_afiliacion;
DELIMITER $$
CREATE PROCEDURE sp_registrar_afiliacion(IN p_paciente BIGINT,IN p_aseguradora BIGINT,IN p_plan BIGINT,IN p_inicio DATE,IN p_fin DATE)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE v_patient BIGINT; DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 IF p_inicio IS NULL OR (p_fin IS NOT NULL AND p_fin<p_inicio) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Vigencia de afiliación inválida'; END IF;
 IF NOT EXISTS(SELECT 1 FROM plans WHERE id=p_plan AND code<>'PARTICULAR') THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='PARTICULAR no es una afiliación a aseguradora'; END IF;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 SELECT id INTO v_patient FROM patients WHERE id=p_paciente FOR UPDATE;
 IF v_patient IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Paciente inexistente'; END IF;
 IF EXISTS(SELECT 1 FROM patient_affiliations WHERE patient_id=p_paciente AND start_date<=COALESCE(p_fin,'9999-12-31') AND COALESCE(end_date,'9999-12-31')>=p_inicio) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La afiliación se superpone con otra del paciente'; END IF;
 -- No introducir cobertura retroactiva que contradiga una factura histórica emitida como particular.
 IF EXISTS(SELECT 1 FROM invoices i JOIN encounters e ON e.id=i.encounter_id JOIN appointments a ON a.id=e.appointment_id WHERE a.patient_id=p_paciente AND DATE(e.attended_at)>=p_inicio AND (p_fin IS NULL OR DATE(e.attended_at)<=p_fin)) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La nueva afiliación afectaría atenciones ya facturadas'; END IF;
 INSERT INTO patient_affiliations(patient_id,insurer_id,plan_id,start_date,end_date,is_active) VALUES(p_paciente,p_aseguradora,p_plan,p_inicio,p_fin,TRUE);
 COMMIT;
END$$
DELIMITER ;

-- Apoyo administrativo: bloquea plan, igual que facturar; la tarifa antigua nunca cambia facturas existentes.
DROP PROCEDURE IF EXISTS sp_registrar_tarifa;
DELIMITER $$
CREATE PROCEDURE sp_registrar_tarifa(IN p_servicio BIGINT,IN p_plan BIGINT,IN p_inicio DATE,IN p_fin DATE,IN p_precio DECIMAL(12,2))
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE v_plan BIGINT; DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 IF p_inicio IS NULL OR (p_fin IS NOT NULL AND p_fin<=p_inicio) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Vigencia de tarifa inválida'; END IF;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 SELECT id INTO v_plan FROM plans WHERE id=p_plan FOR UPDATE;
 IF v_plan IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Plan inexistente'; END IF;
 IF EXISTS(SELECT 1 FROM service_rates WHERE service_id=p_servicio AND plan_id=p_plan AND valid_from<=COALESCE(p_fin,'9999-12-31') AND COALESCE(valid_to,'9999-12-31')>=p_inicio) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La tarifa se superpone con otra del servicio y plan'; END IF;
 INSERT INTO service_rates(service_id,plan_id,valid_from,valid_to,price) VALUES(p_servicio,p_plan,p_inicio,p_fin,p_precio);
 COMMIT;
END$$
DELIMITER ;

-- Apoyo administrativo: protege contra la operación inversa, crear una novedad sobre citas existentes.
DROP PROCEDURE IF EXISTS sp_registrar_novedad;
DELIMITER $$
CREATE PROCEDURE sp_registrar_novedad(IN p_medico BIGINT,IN p_tipo VARCHAR(20),IN p_inicio DATETIME,IN p_fin DATETIME)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE v_doc BIGINT; DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 IF p_inicio IS NULL OR p_fin IS NULL OR p_fin<=p_inicio THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Intervalo de novedad inválido'; END IF;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 SELECT id INTO v_doc FROM doctors WHERE id=p_medico FOR UPDATE;
 IF v_doc IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Médico inexistente'; END IF;
 IF EXISTS(SELECT 1 FROM appointments WHERE doctor_id=p_medico AND status<>'CANCELADA' AND starts_at<p_fin AND ends_at>p_inicio) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Cancele o reprograme las citas antes de registrar la novedad'; END IF;
 INSERT INTO doctor_absences(doctor_id,reason,starts_at,ends_at) VALUES(p_medico,p_tipo,p_inicio,p_fin);
 COMMIT;
END$$
DELIMITER ;

-- Apoyo administrativo: un consultorio y un médico no pueden tener horarios semanales simultáneos.
DROP PROCEDURE IF EXISTS sp_registrar_horario;
DELIMITER $$
CREATE PROCEDURE sp_registrar_horario(IN p_medico BIGINT,IN p_consultorio BIGINT,IN p_dia TINYINT,IN p_inicio TIME,IN p_fin TIME)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
DECLARE v_doc BIGINT; DECLARE v_branch BIGINT; DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 IF p_inicio IS NULL OR p_fin IS NULL OR p_fin<=p_inicio THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Intervalo de horario inválido'; END IF;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 SELECT id INTO v_doc FROM doctors WHERE id=p_medico FOR UPDATE;
 SELECT branch_id INTO v_branch FROM consulting_rooms WHERE id=p_consultorio FOR UPDATE;
 IF v_doc IS NULL OR v_branch IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Médico o consultorio inexistente'; END IF;
 IF NOT EXISTS(SELECT 1 FROM doctor_branches WHERE doctor_id=p_medico AND branch_id=v_branch) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El médico no atiende en esta sede'; END IF;
 IF EXISTS(SELECT 1 FROM doctor_schedules WHERE weekday=p_dia AND (doctor_id=p_medico OR consulting_room_id=p_consultorio) AND start_time<p_fin AND end_time>p_inicio) THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Horario superpuesto para médico o consultorio'; END IF;
 INSERT INTO doctor_schedules(doctor_id,consulting_room_id,weekday,start_time,end_time) VALUES(p_medico,p_consultorio,p_dia,p_inicio,p_fin);
 COMMIT;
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

-- Pruebas P1-P5. Los cambios de prueba se limpian aquí, antes de instalar T2 (prohibición de DELETE de facturas).
SET @dt=(SELECT id FROM document_types WHERE code='CC');
SET @actor=(SELECT id FROM users WHERE username=SUBSTRING_INDEX(USER(),'@',1));
SET @doc=(SELECT id FROM doctors WHERE medical_license='RM01');
SET @spec=(SELECT specialty_id FROM doctor_specialties WHERE doctor_id=@doc ORDER BY specialty_id LIMIT 1);
SET @room=(SELECT id FROM consulting_rooms WHERE room_number='101');
SET @type=(SELECT id FROM appointment_types WHERE code='TIP01');
SET @reason=(SELECT id FROM cancellation_reasons ORDER BY id LIMIT 1);
SET @dx=(SELECT id FROM diagnoses WHERE code='I10');
SET @svc=(SELECT id FROM services ORDER BY id LIMIT 1);
CALL sp_registrar_paciente(@dt,'TEST-P1','Prueba','Temporal','1990-01-01','FEMENINO','Prueba','Bucaramanga',NULL,'3009999999',@new_patient);
CALL sp_test_assert((SELECT COUNT(*)=1 FROM patient_phones WHERE patient_id=@new_patient AND is_primary),'P1 paciente con teléfono principal');
-- ⚠️ ESPERADO: ERROR 1644 P1 duplicado
CALL sp_test_expect('CALL sp_registrar_paciente(@dt,''TEST-P1'',''Prueba'',''Temporal'',''1990-01-01'',''FEMENINO'',''Prueba'',''Bucaramanga'',NULL,''3009999999'',@ignored)',1644);
CALL sp_agendar_cita(@new_patient,@doc,@spec,@room,@type,'2026-12-01 10:00:00',@actor,@new_appointment);
CALL sp_test_assert(@new_appointment IS NOT NULL,'P3 agenda válida');
-- ⚠️ ESPERADO: ERROR 1644 P3 cruce de agenda
CALL sp_test_expect('CALL sp_agendar_cita(@new_patient,@doc,@spec,@room,@type,''2026-12-01 10:00:00'',@actor,@ignored)',1644);
CALL sp_cancelar_cita(@new_appointment,@reason,@actor,CURRENT_TIMESTAMP());
CALL sp_test_assert((SELECT status='CANCELADA' FROM appointments WHERE id=@new_appointment),'P2 cancelación válida');
-- ⚠️ ESPERADO: ERROR 1644 P2 ya cancelada
CALL sp_test_expect('CALL sp_cancelar_cita(@new_appointment,@reason,@actor,CURRENT_TIMESTAMP())',1644);
CALL sp_agendar_cita(@new_patient,@doc,@spec,@room,@type,'2026-11-30 10:00:00',@actor,@billing_appointment);
CALL sp_registrar_atencion(@billing_appointment,'2026-11-30 10:00:00',@dx,@svc,'Prueba P4',@actor,@new_encounter);
-- Atomicidad P4: provocar una tarifa ausente y comprobar que no queda factura parcial.
INSERT INTO services(cups_code,name) VALUES('TEST-NORATE','Servicio temporal sin tarifa');
SET @no_rate_service=LAST_INSERT_ID();
INSERT INTO encounter_services(encounter_id,service_id,quantity) VALUES(@new_encounter,@no_rate_service,1);
-- ⚠️ ESPERADO: ERROR 1644 P4 tarifa ausente: reversión completa
CALL sp_test_expect('CALL sp_facturar_atencion(@new_encounter,''2026-11-30 11:00:00'',@ignored)',1644);
CALL sp_test_assert((SELECT COUNT(*)=0 FROM invoices WHERE encounter_id=@new_encounter),'P4 error no deja factura parcial');
DELETE FROM encounter_services WHERE encounter_id=@new_encounter AND service_id=@no_rate_service;
DELETE FROM services WHERE id=@no_rate_service;
CALL sp_facturar_atencion(@new_encounter,'2026-11-30 11:00:00',@new_invoice);
CALL sp_test_assert((SELECT total=patient_amount AND insurer_id IS NULL FROM invoices WHERE id=@new_invoice),'P4 particular paga cien por ciento');
-- ⚠️ ESPERADO: ERROR 1644 P4 factura duplicada
CALL sp_test_expect('CALL sp_facturar_atencion(@new_encounter,''2026-11-30 11:00:00'',@ignored)',1644);
CALL sp_reporte_produccion('2026-11-01','2026-11-30');
-- ⚠️ ESPERADO: ERROR 1644 P5 intervalo invertido
CALL sp_test_expect('CALL sp_reporte_produccion(''2026-12-01'',''2026-11-01'')',1644);
-- Limpieza del escenario temporal (todavía no existe T2). No borra facturas de la carga de negocio.
DELETE FROM invoice_items WHERE invoice_id=@new_invoice;
DELETE FROM invoices WHERE id=@new_invoice;
DELETE FROM encounter_services WHERE encounter_id=@new_encounter;
DELETE FROM encounter_diagnoses WHERE encounter_id=@new_encounter;
DELETE FROM encounters WHERE id=@new_encounter;
DELETE FROM appointment_status_history WHERE appointment_id IN(@new_appointment,@billing_appointment);
DELETE FROM appointments WHERE id IN(@new_appointment,@billing_appointment);
DELETE FROM patient_phones WHERE patient_id=@new_patient;
DELETE FROM patients WHERE id=@new_patient;

DROP PROCEDURE IF EXISTS sp_test_expect;
DROP PROCEDURE IF EXISTS sp_test_assert;
