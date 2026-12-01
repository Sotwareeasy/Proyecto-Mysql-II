-- MediCita IPS | Examen: programa de pacientes cronicos
-- Ejecutar DESPUES de 01 a 08, como DBA, con el cliente mysql o Workbench (script completo).
-- Corte reproducible: cierre del 2026-11-30. Fechas futuras hasta enero de 2027.
-- Excepcion autorizada: agregar patients.is_active desde 09 para poder cumplir RC-02.
-- Los unicos cambios de datos base son diagnosticos secundarios y pruebas de estado restauradas.
USE medicita_ips;
SET SESSION sql_mode='STRICT_TRANS_TABLES,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION';
SET SESSION time_zone='-05:00';
SET @cutoff=DATE('2026-11-30');

/* 1. DDL */
-- Deshabilitar la ejecucion anterior antes de reconstruir sus tablas.
DROP EVENT IF EXISTS evt_alertar_sin_control_diario;
DROP TABLE IF EXISTS program_alerts;
DROP TABLE IF EXISTS control_measurements;
DROP TABLE IF EXISTS program_controls;
DROP TABLE IF EXISTS program_enrollments;
DROP TABLE IF EXISTS program_goals;

-- Migracion repetible. No cambia 01_ddl.sql. No se confunde afiliacion activa con paciente activo.
SET @migration=IF(EXISTS(SELECT 1 FROM information_schema.columns
 WHERE table_schema=DATABASE() AND table_name='patients' AND column_name='is_active'),
 'DO 0','ALTER TABLE patients ADD COLUMN is_active BOOLEAN NOT NULL DEFAULT TRUE CHECK(is_active IN (0,1))');
PREPARE migration_stmt FROM @migration;
EXECUTE migration_stmt;
DEALLOCATE PREPARE migration_stmt;

CREATE TABLE program_goals (
 id BIGINT AUTO_INCREMENT PRIMARY KEY,
 program ENUM('HIPERTENSION','DIABETES') NOT NULL,
 indicator ENUM('PRESION_SISTOLICA','PRESION_DIASTOLICA','GLUCOSA_AYUNAS','HBA1C','IMC','LDL') NOT NULL,
 minimum_value DECIMAL(10,2), maximum_value DECIMAL(10,2), unit VARCHAR(15) NOT NULL,
 UNIQUE(program,indicator),
 CHECK(minimum_value IS NOT NULL OR maximum_value IS NOT NULL),
 CHECK(minimum_value IS NULL OR maximum_value IS NULL OR maximum_value>minimum_value)
) ENGINE=InnoDB;

CREATE TABLE program_enrollments (
 id BIGINT AUTO_INCREMENT PRIMARY KEY,
 patient_id BIGINT NOT NULL,
 program ENUM('HIPERTENSION','DIABETES') NOT NULL,
 doctor_id BIGINT NOT NULL, enrolled_on DATE NOT NULL,
 interval_days SMALLINT NOT NULL CHECK(interval_days IN(30,60,90)),
 status ENUM('ACTIVA','EGRESADA') NOT NULL DEFAULT 'ACTIVA',
 discharged_on DATE, discharge_reason VARCHAR(250),
 UNIQUE(patient_id,program),
 CHECK((status='EGRESADA')=(discharged_on IS NOT NULL)),
 CHECK((status='EGRESADA' AND discharge_reason IS NOT NULL AND CHAR_LENGTH(TRIM(discharge_reason))>0)
    OR (status='ACTIVA' AND discharge_reason IS NULL)),
 CHECK(discharged_on IS NULL OR discharged_on>=enrolled_on),
 FOREIGN KEY(patient_id) REFERENCES patients(id),
 FOREIGN KEY(doctor_id) REFERENCES doctors(id)
) ENGINE=InnoDB;

CREATE TABLE program_controls (
 id BIGINT AUTO_INCREMENT PRIMARY KEY,
 enrollment_id BIGINT NOT NULL, scheduled_on DATE NOT NULL,
 control_type ENUM('ENFERMERIA','MEDICINA') NOT NULL DEFAULT 'ENFERMERIA',
 status ENUM('PROGRAMADO','REALIZADO','INCUMPLIDO','CANCELADO') NOT NULL DEFAULT 'PROGRAMADO',
 performed_at DATETIME, encounter_id BIGINT UNIQUE, note VARCHAR(500),
 UNIQUE(enrollment_id,scheduled_on),
 CHECK((status='REALIZADO')=(performed_at IS NOT NULL)),
 CHECK(encounter_id IS NULL OR control_type='MEDICINA'),
 FOREIGN KEY(enrollment_id) REFERENCES program_enrollments(id),
 FOREIGN KEY(encounter_id) REFERENCES encounters(id),
 INDEX(enrollment_id,status,performed_at)
) ENGINE=InnoDB;

CREATE TABLE control_measurements (
 id BIGINT AUTO_INCREMENT PRIMARY KEY,
 control_id BIGINT NOT NULL,
 indicator ENUM('PRESION_SISTOLICA','PRESION_DIASTOLICA','GLUCOSA_AYUNAS','HBA1C','IMC','LDL') NOT NULL,
 measured_value DECIMAL(10,2) NOT NULL CHECK(measured_value>0),
 UNIQUE(control_id,indicator),
 FOREIGN KEY(control_id) REFERENCES program_controls(id)
) ENGINE=InnoDB;

CREATE TABLE program_alerts (
 id BIGINT AUTO_INCREMENT PRIMARY KEY,
 enrollment_id BIGINT NOT NULL,
 alert_type ENUM('FUERA_DE_META','SIN_CONTROL') NOT NULL,
 measurement_id BIGINT UNIQUE,
 created_at DATETIME NOT NULL, detail VARCHAR(500) NOT NULL,
 status ENUM('ABIERTA','GESTIONADA') NOT NULL DEFAULT 'ABIERTA',
 managed_at DATETIME, management_note VARCHAR(500),
 -- Una sola SIN_CONTROL ABIERTA por inscripcion, incluso ante dos sesiones simultaneas.
 open_overdue_enrollment_id BIGINT GENERATED ALWAYS AS
 (CASE WHEN alert_type='SIN_CONTROL' AND status='ABIERTA' THEN enrollment_id ELSE NULL END) STORED UNIQUE,
 CHECK((alert_type='FUERA_DE_META')=(measurement_id IS NOT NULL)),
 CHECK((status='GESTIONADA')=(managed_at IS NOT NULL)),
 CHECK((status='GESTIONADA' AND management_note IS NOT NULL AND CHAR_LENGTH(TRIM(management_note))>0)
    OR (status='ABIERTA' AND management_note IS NULL)),
 CHECK(managed_at IS NULL OR managed_at>=created_at),
 FOREIGN KEY(enrollment_id) REFERENCES program_enrollments(id),
 FOREIGN KEY(measurement_id) REFERENCES control_measurements(id)
) ENGINE=InnoDB;

/* 2. DML */
-- Auxiliares de prueba, no objetos de negocio. Los errores esperados no interrumpen el script.
DROP PROCEDURE IF EXISTS sp_cr_assert;
DROP PROCEDURE IF EXISTS sp_cr_expect;
DELIMITER $$
CREATE PROCEDURE sp_cr_assert(IN p_ok BOOLEAN,IN p_message VARCHAR(128))
SQL SECURITY INVOKER
BEGIN
 IF p_ok IS NULL OR NOT p_ok THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT=p_message; END IF;
 SELECT 'PRUEBA_OK' AS resultado,p_message AS prueba;
END$$
CREATE PROCEDURE sp_cr_expect(IN p_sql TEXT,IN p_error INT,IN p_text VARCHAR(128))
SQL SECURITY INVOKER
BEGIN
 DECLARE v_code INT DEFAULT 0;
 DECLARE v_message TEXT DEFAULT '';
 DECLARE v_prepared BOOLEAN DEFAULT FALSE;
 SET @cr_statement=p_sql;
 BEGIN
  DECLARE CONTINUE HANDLER FOR SQLEXCEPTION, SQLWARNING
  BEGIN GET DIAGNOSTICS CONDITION 1 v_code=MYSQL_ERRNO,v_message=MESSAGE_TEXT; END;
  PREPARE cr_statement FROM @cr_statement;
  IF v_code=0 THEN SET v_prepared=TRUE; EXECUTE cr_statement; END IF;
 END;
 IF v_prepared THEN DEALLOCATE PREPARE cr_statement; END IF;
 IF v_code<>p_error OR (p_text IS NOT NULL AND LOCATE(p_text,v_message)=0) THEN
  SELECT p_error AS esperado,v_code AS obtenido,v_message AS mensaje;
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La prueba no fallo por la causa esperada';
 END IF;
 SELECT 'ERROR_ESPERADO_OK' AS resultado,v_code AS codigo,v_message AS mensaje;
END$$
DELIMITER ;

-- Carga atomica; la seleccion usa claves naturales del DML base, nunca ids supuestos.
DROP PROCEDURE IF EXISTS sp_cr_seed;
DELIMITER $$
CREATE PROCEDURE sp_cr_seed()
SQL SECURITY INVOKER
BEGIN
 DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 START TRANSACTION;
 INSERT INTO program_goals(program,indicator,minimum_value,maximum_value,unit) VALUES
 ('HIPERTENSION','PRESION_SISTOLICA',NULL,139,'mmHg'),
 ('HIPERTENSION','PRESION_DIASTOLICA',NULL,89,'mmHg'),
 ('HIPERTENSION','IMC',18.5,24.9,'kg/m²'),
 ('HIPERTENSION','LDL',NULL,129,'mg/dL'),
 ('DIABETES','GLUCOSA_AYUNAS',80,130,'mg/dL'),
 ('DIABETES','HBA1C',NULL,6.9,'%'),
 ('DIABETES','PRESION_SISTOLICA',NULL,139,'mmHg'),
 ('DIABETES','PRESION_DIASTOLICA',NULL,89,'mmHg'),
 ('DIABETES','IMC',18.5,24.9,'kg/m²'),
 ('DIABETES','LDL',NULL,99,'mg/dL');

 -- Busqueda activa: diagnosticos secundarios, sin reemplazar el principal ni repetir codigos.
 -- Primeras atenciones reales; la relacion encounter_diagnoses constituye confirmacion en este modelo.
 INSERT INTO encounter_diagnoses(encounter_id,diagnosis_id,is_primary)
 SELECT e.id,d.id,FALSE
 FROM encounters e JOIN appointments a ON a.id=e.appointment_id
 JOIN patients p ON p.id=a.patient_id CROSS JOIN diagnoses d
 WHERE p.document_number IN('P01','P02','P03','P04','P05','P06','P07','P08','P09','P10','P11','P14','P17','P20')
 AND d.code='I10' AND e.attended_at<'2026-10-06'
 AND NOT EXISTS(SELECT 1 FROM encounter_diagnoses ed WHERE ed.encounter_id=e.id AND ed.diagnosis_id=d.id);
 INSERT INTO encounter_diagnoses(encounter_id,diagnosis_id,is_primary)
 SELECT e.id,d.id,FALSE FROM encounters e JOIN appointments a ON a.id=e.appointment_id
 JOIN patients p ON p.id=a.patient_id CROSS JOIN diagnoses d
 WHERE p.document_number IN('P01','P02','P14') AND d.code='E11' AND e.attended_at<'2026-10-06'
 AND NOT EXISTS(SELECT 1 FROM encounter_diagnoses ed WHERE ed.encounter_id=e.id AND ed.diagnosis_id=d.id);

 INSERT INTO program_enrollments(patient_id,program,doctor_id,enrolled_on,interval_days,status,discharged_on,discharge_reason)
 SELECT p.id,'HIPERTENSION',a.doctor_id,DATE(e.attended_at),
 CASE WHEN p.document_number IN('P03','P04') THEN 60 ELSE 30 END,
 CASE WHEN p.document_number='P10' THEN 'EGRESADA' ELSE 'ACTIVA' END,
 CASE WHEN p.document_number='P10' THEN '2026-11-20' ELSE NULL END,
 CASE WHEN p.document_number='P10' THEN 'Traslado de ciudad' ELSE NULL END
 FROM patients p JOIN appointments a ON a.patient_id=p.id
 JOIN encounters e ON e.appointment_id=a.id JOIN doctors d ON d.id=a.doctor_id AND d.is_active
 WHERE p.document_number IN('P01','P02','P03','P04','P05','P06','P07','P08','P09','P10','P11','P14')
 AND e.id=(SELECT e2.id FROM encounters e2 JOIN appointments a2 ON a2.id=e2.appointment_id
 WHERE a2.patient_id=p.id ORDER BY e2.attended_at,e2.id LIMIT 1);
 INSERT INTO program_enrollments(patient_id,program,doctor_id,enrolled_on,interval_days)
 SELECT p.id,'DIABETES',h.doctor_id,'2026-09-08',90 FROM patients p
 JOIN program_enrollments h ON h.patient_id=p.id AND h.program='HIPERTENSION'
 WHERE p.document_number='P01';

 -- Diez controles de noviembre. P11 nunca ha venido; P14 conserva solamente un control antiguo.
 INSERT INTO program_controls(enrollment_id,scheduled_on,control_type,status,performed_at,note)
 SELECT pe.id,'2026-11-10','ENFERMERIA','REALIZADO','2026-11-10 09:00:00','Control inicial de noviembre'
 FROM program_enrollments pe JOIN patients p ON p.id=pe.patient_id
 WHERE pe.program='HIPERTENSION' AND p.document_number BETWEEN 'P01' AND 'P10';
 INSERT INTO program_controls(enrollment_id,scheduled_on,control_type,status,performed_at,note)
 SELECT pe.id,'2026-10-10','ENFERMERIA','REALIZADO','2026-10-10 09:00:00','Ultimo control antiguo'
 FROM program_enrollments pe JOIN patients p ON p.id=pe.patient_id WHERE p.document_number='P14';
 -- Una atencion real enlazada, del mismo paciente; anterior al control de noviembre para la bonificacion.
 INSERT INTO program_controls(enrollment_id,scheduled_on,control_type,status,performed_at,encounter_id,note)
 SELECT pe.id,DATE(e.attended_at),'MEDICINA','REALIZADO',e.attended_at,e.id,'Control dentro de consulta medica'
 FROM program_enrollments pe JOIN patients p ON p.id=pe.patient_id
 JOIN appointments a ON a.patient_id=p.id JOIN encounters e ON e.appointment_id=a.id
 WHERE p.document_number='P02' AND pe.program='HIPERTENSION'
 AND e.id=(SELECT e2.id FROM encounters e2 JOIN appointments a2 ON a2.id=e2.appointment_id
 WHERE a2.patient_id=p.id AND e2.attended_at>='2026-10-01' AND e2.attended_at<'2026-11-01'
 ORDER BY e2.attended_at,e2.id LIMIT 1);
 INSERT INTO program_controls(enrollment_id,scheduled_on,control_type,note)
 SELECT id,'2026-12-10','ENFERMERIA','Confirmar por telefono' FROM program_enrollments WHERE status='ACTIVA';
 INSERT INTO program_controls(enrollment_id,scheduled_on,control_type,status,note)
 SELECT pe.id,'2026-11-15','ENFERMERIA','PROGRAMADO','Pendiente vencido para probar evento'
 FROM program_enrollments pe JOIN patients p ON p.id=pe.patient_id WHERE p.document_number='P11';
 INSERT INTO program_controls(enrollment_id,scheduled_on,control_type,status,note)
 SELECT pe.id,'2026-11-12','ENFERMERIA','INCUMPLIDO','Paciente no asistio'
 FROM program_enrollments pe JOIN patients p ON p.id=pe.patient_id WHERE p.document_number='P14';
 INSERT INTO program_controls(enrollment_id,scheduled_on,control_type,status,note)
 SELECT pe.id,'2026-11-13','ENFERMERIA','CANCELADO','Cancelado por viaje'
 FROM program_enrollments pe JOIN patients p ON p.id=pe.patient_id
 WHERE p.document_number='P01' AND pe.program='HIPERTENSION';

 -- 10 sistolicas fuera de meta y 10 diastolicas exactamente en el limite inclusivo.
 INSERT INTO control_measurements(control_id,indicator,measured_value)
 SELECT id,'PRESION_SISTOLICA',150 FROM program_controls WHERE scheduled_on='2026-11-10' AND status='REALIZADO';
 INSERT INTO control_measurements(control_id,indicator,measured_value)
 SELECT id,'PRESION_DIASTOLICA',89 FROM program_controls WHERE scheduled_on='2026-11-10' AND status='REALIZADO';
 INSERT INTO control_measurements(control_id,indicator,measured_value)
 SELECT pc.id,'LDL',160 FROM program_controls pc JOIN program_enrollments pe ON pe.id=pc.enrollment_id
 JOIN patients p ON p.id=pe.patient_id WHERE pc.scheduled_on='2026-11-10' AND p.document_number IN('P01','P02');
 INSERT INTO control_measurements(control_id,indicator,measured_value)
 SELECT id,'IMC',24.9 FROM program_controls WHERE scheduled_on='2026-11-10';
 -- Segunda fuente ganadora en la bonificacion: control mas reciente que los signos de consulta.
 INSERT INTO program_controls(enrollment_id,scheduled_on,control_type,status,performed_at,note)
 SELECT pe.id,'2026-11-25','ENFERMERIA','REALIZADO','2026-11-25 09:00:00','Seguimiento reciente'
 FROM program_enrollments pe JOIN patients p ON p.id=pe.patient_id
 WHERE p.document_number='P03' AND pe.program='HIPERTENSION';
 INSERT INTO control_measurements(control_id,indicator,measured_value)
 SELECT id,'PRESION_SISTOLICA',138 FROM program_controls WHERE scheduled_on='2026-11-25';
 -- El trigger aun no existe: semillas calculadas con la misma regla, sin columna fuera_de_meta.
 INSERT INTO program_alerts(enrollment_id,alert_type,measurement_id,created_at,detail)
 SELECT pc.enrollment_id,'FUERA_DE_META',m.id,pc.performed_at,
 CONCAT(m.indicator,': valor=',m.measured_value,'; minimo=',COALESCE(CAST(g.minimum_value AS CHAR),'sin limite'),
 '; maximo=',COALESCE(CAST(g.maximum_value AS CHAR),'sin limite'),' ',g.unit)
 FROM control_measurements m JOIN program_controls pc ON pc.id=m.control_id
 JOIN program_enrollments pe ON pe.id=pc.enrollment_id
 JOIN program_goals g ON g.program=pe.program AND g.indicator=m.indicator
 WHERE (g.minimum_value IS NOT NULL AND m.measured_value<g.minimum_value)
 OR (g.maximum_value IS NOT NULL AND m.measured_value>g.maximum_value);
 COMMIT;
END$$
DELIMITER ;
CALL sp_cr_seed();
DROP PROCEDURE IF EXISTS sp_cr_seed;

-- UPDATE exigido, con SELECT previo: gestion documentada de una alerta real.
SET @alert_to_manage=(SELECT MIN(id) FROM program_alerts);
SELECT * FROM program_alerts WHERE id=@alert_to_manage;
UPDATE program_alerts SET status='GESTIONADA',managed_at='2026-11-11 10:00:00',
 management_note='Se contacto al paciente y se confirmo seguimiento' WHERE id=@alert_to_manage;
-- Claves para las pruebas, obtenidas por claves naturales.
SET @enrollment_h=(SELECT pe.id FROM program_enrollments pe JOIN patients p ON p.id=pe.patient_id WHERE p.document_number='P01' AND pe.program='HIPERTENSION');
SET @enrollment_d=(SELECT pe.id FROM program_enrollments pe JOIN patients p ON p.id=pe.patient_id WHERE p.document_number='P01' AND pe.program='DIABETES');
SET @never=(SELECT pe.id FROM program_enrollments pe JOIN patients p ON p.id=pe.patient_id WHERE p.document_number='P11');
SET @overdue=(SELECT pe.id FROM program_enrollments pe JOIN patients p ON p.id=pe.patient_id WHERE p.document_number='P14');
SET @patient_candidate=(SELECT id FROM patients WHERE document_number='P17');
SET @doctor_active=(SELECT MIN(id) FROM doctors WHERE is_active);
-- ⚠️ ESPERADO: ERROR 1062 inscripcion duplicada.
CALL sp_cr_expect('INSERT INTO program_enrollments(patient_id,program,doctor_id,enrolled_on,interval_days) SELECT patient_id,program,doctor_id,enrolled_on,interval_days FROM program_enrollments WHERE id=@enrollment_h',1062,NULL);
-- ⚠️ ESPERADO: ERROR 3819 intervalo no permitido.
CALL sp_cr_expect('UPDATE program_enrollments SET interval_days=45 WHERE id=@enrollment_h',3819,NULL);
-- ⚠️ ESPERADO: ERROR 3819 egreso sin fecha y motivo.
CALL sp_cr_expect('UPDATE program_enrollments SET status=''EGRESADA'' WHERE id=@enrollment_h',3819,NULL);
-- ⚠️ ESPERADO: ERROR 3819 meta sin limites.
CALL sp_cr_expect('UPDATE program_goals SET minimum_value=NULL,maximum_value=NULL WHERE program=''HIPERTENSION'' AND indicator=''IMC''',3819,NULL);
-- ⚠️ ESPERADO: ERROR 3819 limites iguales.
CALL sp_cr_expect('UPDATE program_goals SET minimum_value=139,maximum_value=139 WHERE program=''HIPERTENSION'' AND indicator=''PRESION_SISTOLICA''',3819,NULL);
-- ⚠️ ESPERADO: ERROR 3819 control realizado sin fecha.
CALL sp_cr_expect('UPDATE program_controls SET status=''REALIZADO'' WHERE enrollment_id=@never AND scheduled_on=''2026-11-15''',3819,NULL);
-- ⚠️ ESPERADO: ERROR 3819 control programado con fecha de realizacion.
CALL sp_cr_expect('UPDATE program_controls SET performed_at=''2026-11-15 09:00:00'' WHERE enrollment_id=@never AND scheduled_on=''2026-11-15''',3819,NULL);
-- ⚠️ ESPERADO: ERROR 1062 indicador duplicado.
CALL sp_cr_expect('INSERT INTO control_measurements(control_id,indicator,measured_value) SELECT control_id,indicator,measured_value FROM control_measurements ORDER BY id LIMIT 1',1062,NULL);
-- ⚠️ ESPERADO: ERROR 3819 valor no positivo.
CALL sp_cr_expect('UPDATE control_measurements SET measured_value=0 WHERE id=(SELECT id FROM (SELECT MIN(id) id FROM control_measurements) x)',3819,NULL);
-- ⚠️ ESPERADO: ERROR 3819 alerta fuera de meta sin medicion.
CALL sp_cr_expect('INSERT INTO program_alerts(enrollment_id,alert_type,created_at,detail) VALUES(@enrollment_h,''FUERA_DE_META'',''2026-11-10 09:00:00'',''Invalida'')',3819,NULL);
CALL sp_cr_assert((SELECT COUNT(*)=10 FROM program_goals),'Diez metas exactas');
CALL sp_cr_assert((SELECT COUNT(*)>=10 FROM program_enrollments),'Minimo diez inscripciones');
CALL sp_cr_assert((SELECT COUNT(*)>=10 FROM program_controls),'Minimo diez controles');
CALL sp_cr_assert((SELECT COUNT(*)>=10 FROM control_measurements),'Minimo diez mediciones');
CALL sp_cr_assert((SELECT COUNT(*)>=10 FROM program_alerts),'Minimo diez alertas');

/* 3. DQL */
-- Q1. Llamadas de diciembre. JOIN y LEFT JOIN conservan al paciente sin telefono principal.
SELECT pc.scheduled_on AS fecha_control,CONCAT(p.first_name,' ',p.last_name) AS paciente,
 COALESCE(ph.phone_number,'') AS telefono_principal,pe.program AS programa,
 pc.control_type AS tipo_control,CONCAT(d.first_name,' ',d.last_name) AS medico_tratante
FROM program_controls pc JOIN program_enrollments pe ON pe.id=pc.enrollment_id
JOIN patients p ON p.id=pe.patient_id JOIN doctors d ON d.id=pe.doctor_id
LEFT JOIN patient_phones ph ON ph.patient_id=p.id AND ph.is_primary
WHERE pc.status='PROGRAMADO' AND pc.scheduled_on>='2026-12-01' AND pc.scheduled_on<'2027-01-01'
ORDER BY fecha_control,paciente;

-- Q2. Mediciones realizadas en noviembre fuera de meta. Limites inclusivos; JOIN excluye indicadores sin meta.
SELECT pc.performed_at AS fecha,CONCAT(p.first_name,' ',p.last_name) AS paciente,
 pe.program AS programa,m.indicator AS indicador,m.measured_value AS valor,
 g.minimum_value AS meta_minima,g.maximum_value AS meta_maxima
FROM control_measurements m JOIN program_controls pc ON pc.id=m.control_id
JOIN program_enrollments pe ON pe.id=pc.enrollment_id JOIN patients p ON p.id=pe.patient_id
JOIN program_goals g ON g.program=pe.program AND g.indicator=m.indicator
WHERE pc.status='REALIZADO' AND pc.performed_at>='2026-11-01' AND pc.performed_at<'2026-12-01'
AND ((g.minimum_value IS NOT NULL AND m.measured_value<g.minimum_value)
 OR (g.maximum_value IS NOT NULL AND m.measured_value>g.maximum_value))
ORDER BY fecha,paciente,indicador;

-- Q3. Cumplimiento por medico. Agregacion condicional: todos los debidos hasta el corte, excepto cancelados.
-- Si existe una realizacion posterior al corte, aun no cuenta como realizada en ese corte.
SELECT CONCAT(d.first_name,' ',d.last_name) AS medico_tratante,COUNT(*) AS controles_debidos,
 SUM(pc.status='REALIZADO' AND pc.performed_at<DATE_ADD(@cutoff,INTERVAL 1 DAY)) AS realizados,
 COUNT(*)-SUM(pc.status='REALIZADO' AND COALESCE(pc.performed_at<DATE_ADD(@cutoff,INTERVAL 1 DAY),FALSE)) AS no_realizados,
 CAST(100.0*SUM(pc.status='REALIZADO' AND COALESCE(pc.performed_at<DATE_ADD(@cutoff,INTERVAL 1 DAY),FALSE))/COUNT(*) AS DECIMAL(6,2)) AS porcentaje_cumplimiento
FROM program_controls pc JOIN program_enrollments pe ON pe.id=pc.enrollment_id
JOIN doctors d ON d.id=pe.doctor_id
WHERE pc.scheduled_on<=@cutoff AND pc.status<>'CANCELADO'
GROUP BY d.id,d.first_name,d.last_name ORDER BY porcentaje_cumplimiento,medico_tratante;

-- Q4. Busqueda activa. NOT EXISTS incluye como ya inscritos tambien a los egresados.
SELECT CONCAT(dt.code,' ',p.document_number) AS documento,CONCAT(p.first_name,' ',p.last_name) AS paciente,
 CASE d.code WHEN 'I10' THEN 'HIPERTENSION' ELSE 'DIABETES' END AS programa_sugerido,
 MAX(e.attended_at) AS ultimo_diagnostico
FROM patients p JOIN document_types dt ON dt.id=p.document_type_id
JOIN appointments a ON a.patient_id=p.id JOIN encounters e ON e.appointment_id=a.id
JOIN encounter_diagnoses ed ON ed.encounter_id=e.id JOIN diagnoses d ON d.id=ed.diagnosis_id
WHERE d.code IN('I10','E11') AND e.attended_at<DATE_ADD(@cutoff,INTERVAL 1 DAY)
AND NOT EXISTS(SELECT 1 FROM program_enrollments pe WHERE pe.patient_id=p.id
 AND pe.program=CASE d.code WHEN 'I10' THEN 'HIPERTENSION' ELSE 'DIABETES' END)
GROUP BY p.id,dt.code,p.document_number,p.first_name,p.last_name,d.code ORDER BY paciente,programa_sugerido;

-- Q5. Atrasos. Subconsulta en FROM preagrega el ultimo control; LEFT JOIN conserva quienes nunca vinieron.
SELECT CONCAT(p.first_name,' ',p.last_name) AS paciente,pe.program AS programa,pe.interval_days AS intervalo_dias,
 last_control.performed_at AS ultimo_control,
 DATEDIFF(@cutoff,COALESCE(DATE(last_control.performed_at),pe.enrolled_on)) AS dias_sin_control,
 DATEDIFF(@cutoff,COALESCE(DATE(last_control.performed_at),pe.enrolled_on))-pe.interval_days AS dias_de_atraso
FROM program_enrollments pe JOIN patients p ON p.id=pe.patient_id
LEFT JOIN (SELECT enrollment_id,MAX(performed_at) AS performed_at FROM program_controls
 WHERE status='REALIZADO' AND performed_at<DATE_ADD(@cutoff,INTERVAL 1 DAY) GROUP BY enrollment_id) last_control
ON last_control.enrollment_id=pe.id
WHERE pe.status='ACTIVA' AND pe.enrolled_on<=@cutoff
AND DATEDIFF(@cutoff,COALESCE(DATE(last_control.performed_at),pe.enrolled_on))>pe.interval_days
ORDER BY dias_de_atraso DESC,paciente,programa;

-- Q6. BONIFICACION. UNION ALL combina ambas fuentes; ROW_NUMBER selecciona una toma por paciente.
-- Incluye controles de ambos programas del hipertenso. Empate horario: CONSULTA, luego mayor id.
-- Sin toma no existe ultima presion: se excluye; no se inventa un valor ni un estado clinico.
WITH readings AS (
 SELECT pe.patient_id,pc.performed_at AS measured_at,'PROGRAMA' AS origin,m.measured_value AS systolic,m.id AS source_id
 FROM control_measurements m JOIN program_controls pc ON pc.id=m.control_id
 JOIN program_enrollments pe ON pe.id=pc.enrollment_id
 WHERE m.indicator='PRESION_SISTOLICA' AND pc.status='REALIZADO' AND pc.performed_at<DATE_ADD(@cutoff,INTERVAL 1 DAY)
 UNION ALL
 SELECT a.patient_id,v.measured_at,'CONSULTA',v.systolic,v.id FROM vital_signs v
 JOIN encounters e ON e.id=v.encounter_id JOIN appointments a ON a.id=e.appointment_id
 WHERE v.measured_at<DATE_ADD(@cutoff,INTERVAL 1 DAY)
), ranked AS (
 SELECT readings.*,ROW_NUMBER() OVER(PARTITION BY patient_id ORDER BY measured_at DESC,
 CASE WHEN origin='CONSULTA' THEN 0 ELSE 1 END,source_id DESC) AS position FROM readings
)
SELECT CONCAT(p.first_name,' ',p.last_name) AS paciente,r.measured_at AS ultima_toma,r.origin AS origen,
 r.systolic AS sistolica,g.maximum_value AS meta_maxima,
 CASE WHEN r.systolic>g.maximum_value THEN 'FUERA_DE_META' ELSE 'EN_META' END AS estado
FROM program_enrollments pe JOIN patients p ON p.id=pe.patient_id
JOIN ranked r ON r.patient_id=p.id AND r.position=1
JOIN program_goals g ON g.program=pe.program AND g.indicator='PRESION_SISTOLICA'
WHERE pe.program='HIPERTENSION' AND pe.status='ACTIVA' AND pe.enrolled_on<=@cutoff
ORDER BY (r.systolic>g.maximum_value) DESC,sistolica DESC,paciente;

/* 4. DQL avanzado */
DROP FUNCTION IF EXISTS fn_dias_sin_control;
DELIMITER $$
CREATE FUNCTION fn_dias_sin_control(p_inscripcion BIGINT,p_fecha DATE)
RETURNS INT
NOT DETERMINISTIC READS SQL DATA
SQL SECURITY DEFINER
BEGIN
 DECLARE v_enrolled DATE;
 DECLARE v_last DATETIME;
 SELECT MAX(enrolled_on) INTO v_enrolled FROM program_enrollments WHERE id=p_inscripcion;
 IF v_enrolled IS NULL OR p_fecha IS NULL THEN RETURN NULL; END IF;
 SELECT MAX(performed_at) INTO v_last FROM program_controls
 WHERE enrollment_id=p_inscripcion AND status='REALIZADO' AND performed_at<DATE_ADD(p_fecha,INTERVAL 1 DAY);
 RETURN DATEDIFF(p_fecha,COALESCE(DATE(v_last),v_enrolled));
END$$
DELIMITER ;
-- Esperado: 51 dias desde 2026-10-10, 56 desde 2026-10-05, 20 desde 2026-11-10,
-- 55 desde inscripcion 2026-09-07 al consultar 2026-11-01, y NULL para inexistente.
SELECT fn_dias_sin_control(@overdue,'2026-11-30') AS atrasado,
 fn_dias_sin_control(@never,'2026-11-30') AS nunca_vino,
 fn_dias_sin_control(@enrollment_h,'2026-11-30') AS al_dia,
 fn_dias_sin_control(@enrollment_h,'2026-11-01') AS antes_del_ultimo_control,
 fn_dias_sin_control(-1,'2026-11-30') AS inexistente;
CALL sp_cr_assert(fn_dias_sin_control(@overdue,'2026-11-30')=51,'Funcion: inscrito atrasado');
CALL sp_cr_assert(fn_dias_sin_control(@never,'2026-11-30')=56,'Funcion: nunca tuvo controles');
CALL sp_cr_assert(fn_dias_sin_control(@enrollment_h,'2026-11-30')=20,'Funcion: inscrito al dia');
CALL sp_cr_assert(fn_dias_sin_control(@enrollment_h,'2026-11-01')=55,'Funcion: ignora realizaciones posteriores a la fecha');
CALL sp_cr_assert(fn_dias_sin_control(-1,'2026-11-30') IS NULL,'Funcion: inscripcion inexistente');

DROP PROCEDURE IF EXISTS sp_inscribir_paciente_cronico;
DELIMITER $$
CREATE PROCEDURE sp_inscribir_paciente_cronico(
 IN p_paciente BIGINT,IN p_programa VARCHAR(30),IN p_medico BIGINT,
 IN p_fecha DATE,IN p_intervalo_dias INT,OUT p_inscripcion_id BIGINT)
SQL SECURITY DEFINER MODIFIES SQL DATA
BEGIN
 DECLARE v_patient_active BOOLEAN DEFAULT NULL;
 DECLARE v_doctor_active BOOLEAN DEFAULT NULL;
 DECLARE v_code VARCHAR(10);
 DECLARE EXIT HANDLER FOR SQLEXCEPTION
 BEGIN ROLLBACK; SET p_inscripcion_id=NULL; RESIGNAL; END;
 SET p_inscripcion_id=NULL;
 IF p_programa IS NULL OR BINARY p_programa NOT IN('HIPERTENSION','DIABETES') THEN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El programa debe ser HIPERTENSION o DIABETES'; END IF;
 IF p_intervalo_dias IS NULL OR p_intervalo_dias NOT IN(30,60,90) THEN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El intervalo debe ser 30, 60 o 90 dias'; END IF;
 IF p_fecha IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La fecha de inscripcion es obligatoria'; END IF;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 START TRANSACTION;
 -- Bloqueo del paciente serializa dos intentos simultaneos de inscripcion.
 BEGIN
  DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_patient_active=NULL;
  SELECT is_active INTO v_patient_active FROM patients WHERE id=p_paciente FOR UPDATE;
 END;
 IF v_patient_active IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El paciente no existe'; END IF;
 IF NOT v_patient_active THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El paciente no esta activo'; END IF;
 BEGIN
  DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_doctor_active=NULL;
  SELECT is_active INTO v_doctor_active FROM doctors WHERE id=p_medico FOR UPDATE;
 END;
 IF v_doctor_active IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El medico tratante no existe'; END IF;
 IF NOT v_doctor_active THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El medico tratante no esta activo'; END IF;
 SET v_code=CASE p_programa WHEN 'HIPERTENSION' THEN 'I10' ELSE 'E11' END;
 IF NOT EXISTS(SELECT 1 FROM encounter_diagnoses ed JOIN diagnoses d ON d.id=ed.diagnosis_id
 JOIN encounters e ON e.id=ed.encounter_id JOIN appointments a ON a.id=e.appointment_id
 WHERE a.patient_id=p_paciente AND d.code=v_code AND e.attended_at<DATE_ADD(p_fecha,INTERVAL 1 DAY)) THEN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El paciente no tiene el diagnostico confirmado a la fecha de inscripcion'; END IF;
 IF EXISTS(SELECT 1 FROM program_enrollments WHERE patient_id=p_paciente AND program=p_programa) THEN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El paciente ya esta inscrito en ese programa, incluso si esta egresado'; END IF;
 INSERT INTO program_enrollments(patient_id,program,doctor_id,enrolled_on,interval_days)
 VALUES(p_paciente,p_programa,p_medico,p_fecha,p_intervalo_dias);
 SET p_inscripcion_id=LAST_INSERT_ID();
 INSERT INTO program_controls(enrollment_id,scheduled_on,control_type,status,note)
 VALUES(p_inscripcion_id,DATE_ADD(p_fecha,INTERVAL p_intervalo_dias DAY),'ENFERMERIA','PROGRAMADO','Primer control generado al inscribir');
 COMMIT;
END$$
DELIMITER ;
-- Todas las validaciones fallidas deben conservar los conteos y devolver el mensaje especifico.
SET @before_enrollments=(SELECT COUNT(*) FROM program_enrollments);
SET @before_controls=(SELECT COUNT(*) FROM program_controls);
-- ⚠️ ESPERADO: ERROR 1644 programa invalido.
CALL sp_cr_expect('CALL sp_inscribir_paciente_cronico(@patient_candidate,''ASMA'',@doctor_active,''2026-10-06'',30,@new_id)',1644,'El programa');
-- ⚠️ ESPERADO: ERROR 1644 intervalo invalido.
CALL sp_cr_expect('CALL sp_inscribir_paciente_cronico(@patient_candidate,''HIPERTENSION'',@doctor_active,''2026-10-06'',45,@new_id)',1644,'El intervalo');
-- ⚠️ ESPERADO: ERROR 1644 paciente inexistente.
CALL sp_cr_expect('CALL sp_inscribir_paciente_cronico(-1,''HIPERTENSION'',@doctor_active,''2026-10-06'',30,@new_id)',1644,'El paciente no existe');
-- Estado temporal para probar RC-02; se restaura. No agrega pacientes ni atenciones.
SET @original_patient_active=(SELECT is_active FROM patients WHERE id=@patient_candidate);
UPDATE patients SET is_active=FALSE WHERE id=@patient_candidate;
-- ⚠️ ESPERADO: ERROR 1644 paciente inactivo.
CALL sp_cr_expect('CALL sp_inscribir_paciente_cronico(@patient_candidate,''HIPERTENSION'',@doctor_active,''2026-10-06'',30,@new_id)',1644,'El paciente no esta activo');
UPDATE patients SET is_active=@original_patient_active WHERE id=@patient_candidate;
-- ⚠️ ESPERADO: ERROR 1644 medico inexistente.
CALL sp_cr_expect('CALL sp_inscribir_paciente_cronico(@patient_candidate,''HIPERTENSION'',-1,''2026-10-06'',30,@new_id)',1644,'El medico tratante no existe');
SET @original_doctor_active=(SELECT is_active FROM doctors WHERE id=@doctor_active);
UPDATE doctors SET is_active=FALSE WHERE id=@doctor_active;
-- ⚠️ ESPERADO: ERROR 1644 medico inactivo. Estado base restaurado inmediatamente.
CALL sp_cr_expect('CALL sp_inscribir_paciente_cronico(@patient_candidate,''HIPERTENSION'',@doctor_active,''2026-10-06'',30,@new_id)',1644,'El medico tratante no esta activo');
UPDATE doctors SET is_active=@original_doctor_active WHERE id=@doctor_active;
SET @without_diagnosis=(SELECT p.id FROM patients p WHERE NOT EXISTS(
 SELECT 1 FROM appointments a JOIN encounters e ON e.appointment_id=a.id
 JOIN encounter_diagnoses ed ON ed.encounter_id=e.id JOIN diagnoses d ON d.id=ed.diagnosis_id
 WHERE a.patient_id=p.id AND d.code='I10') ORDER BY p.id LIMIT 1);
CALL sp_cr_assert(@without_diagnosis IS NOT NULL,'Existe paciente sin diagnostico para prueba negativa');
-- ⚠️ ESPERADO: ERROR 1644 sin diagnostico confirmado.
CALL sp_cr_expect('CALL sp_inscribir_paciente_cronico(@without_diagnosis,''HIPERTENSION'',@doctor_active,''2026-11-30'',30,@new_id)',1644,'no tiene el diagnostico');
-- ⚠️ ESPERADO: ERROR 1644 diagnostico posterior a inscripcion (P17 comienza en octubre).
CALL sp_cr_expect('CALL sp_inscribir_paciente_cronico(@patient_candidate,''HIPERTENSION'',@doctor_active,''2026-09-01'',30,@new_id)',1644,'no tiene el diagnostico');
SET @already_patient=(SELECT patient_id FROM program_enrollments WHERE id=@enrollment_h);
-- ⚠️ ESPERADO: ERROR 1644 inscripcion duplicada.
CALL sp_cr_expect('CALL sp_inscribir_paciente_cronico(@already_patient,''HIPERTENSION'',@doctor_active,''2026-11-30'',30,@new_id)',1644,'ya esta inscrito');
CALL sp_cr_assert((SELECT COUNT(*)=@before_enrollments FROM program_enrollments),'Validaciones no dejan inscripciones parciales');
CALL sp_cr_assert((SELECT COUNT(*)=@before_controls FROM program_controls),'Validaciones no dejan controles parciales');
-- Exito: inscripcion de P17 el 6 de octubre; primer control de enfermeria el 5 de noviembre.
CALL sp_inscribir_paciente_cronico(@patient_candidate,'HIPERTENSION',@doctor_active,'2026-10-06',30,@new_id);
SELECT * FROM program_enrollments WHERE id=@new_id;
SELECT * FROM program_controls WHERE enrollment_id=@new_id;
CALL sp_cr_assert((SELECT COUNT(*)=1 FROM program_controls WHERE enrollment_id=@new_id
 AND scheduled_on='2026-11-05' AND status='PROGRAMADO' AND control_type='ENFERMERIA'),'Inscripcion y primer control creados juntos');

DROP TRIGGER IF EXISTS trg_control_measurements_after_insert;
DELIMITER $$
CREATE TRIGGER trg_control_measurements_after_insert
AFTER INSERT ON control_measurements FOR EACH ROW
BEGIN
 DECLARE v_status VARCHAR(20); DECLARE v_enrollment BIGINT; DECLARE v_performed DATETIME;
 DECLARE v_program VARCHAR(20); DECLARE v_min DECIMAL(10,2); DECLARE v_max DECIMAL(10,2); DECLARE v_unit VARCHAR(15);
 SELECT status,enrollment_id,performed_at INTO v_status,v_enrollment,v_performed
 FROM program_controls WHERE id=NEW.control_id FOR UPDATE;
 IF v_status<>'REALIZADO' THEN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Solo se registran mediciones en un control realizado'; END IF;
 SELECT program INTO v_program FROM program_enrollments WHERE id=v_enrollment;
 SELECT MAX(minimum_value),MAX(maximum_value),MAX(unit) INTO v_min,v_max,v_unit
 FROM program_goals WHERE program=v_program AND indicator=NEW.indicator;
 IF (v_min IS NOT NULL AND NEW.measured_value<v_min) OR (v_max IS NOT NULL AND NEW.measured_value>v_max) THEN
  INSERT INTO program_alerts(enrollment_id,alert_type,measurement_id,created_at,detail)
  VALUES(v_enrollment,'FUERA_DE_META',NEW.id,v_performed,
  CONCAT(NEW.indicator,': valor=',NEW.measured_value,'; minimo=',COALESCE(CAST(v_min AS CHAR),'sin limite'),
   '; maximo=',COALESCE(CAST(v_max AS CHAR),'sin limite'),' ',v_unit));
 END IF;
 -- Escribe program_alerts, no control_measurements: evita error 1442.
END$$
DELIMITER ;

-- Defensa complementaria de RC-09: enfermeria puede cambiar estados, pero no deshacer
-- la realizacion de un control que ya tiene mediciones. No reemplaza el trigger exigido.
DROP TRIGGER IF EXISTS trg_program_controls_before_update;
DELIMITER $$
CREATE TRIGGER trg_program_controls_before_update BEFORE UPDATE ON program_controls FOR EACH ROW
BEGIN
 IF EXISTS(SELECT 1 FROM control_measurements WHERE control_id=OLD.id)
 AND (NEW.status<>'REALIZADO' OR NOT(NEW.performed_at<=>OLD.performed_at)
 OR NEW.enrollment_id<>OLD.enrollment_id OR NOT(NEW.encounter_id<=>OLD.encounter_id)) THEN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Un control con mediciones conserva su realizacion, inscripcion y atencion'; END IF;
 IF NEW.performed_at IS NOT NULL AND DATE(NEW.performed_at)<(SELECT enrolled_on FROM program_enrollments WHERE id=NEW.enrollment_id) THEN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La realizacion no puede preceder a la inscripcion'; END IF;
 IF NEW.encounter_id IS NOT NULL AND NOT EXISTS(
 SELECT 1 FROM encounters e JOIN appointments a ON a.id=e.appointment_id
 JOIN program_enrollments pe ON pe.patient_id=a.patient_id
 WHERE e.id=NEW.encounter_id AND pe.id=NEW.enrollment_id) THEN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La atencion debe pertenecer al paciente de la inscripcion'; END IF;
END$$
DELIMITER ;
DROP TRIGGER IF EXISTS trg_program_controls_before_insert;
DELIMITER $$
CREATE TRIGGER trg_program_controls_before_insert BEFORE INSERT ON program_controls FOR EACH ROW
BEGIN
 IF NEW.scheduled_on<(SELECT enrolled_on FROM program_enrollments WHERE id=NEW.enrollment_id)
 OR (NEW.performed_at IS NOT NULL AND DATE(NEW.performed_at)<(SELECT enrolled_on FROM program_enrollments WHERE id=NEW.enrollment_id)) THEN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='El control no puede preceder a la inscripcion'; END IF;
 IF NEW.encounter_id IS NOT NULL AND NOT EXISTS(
 SELECT 1 FROM encounters e JOIN appointments a ON a.id=e.appointment_id
 JOIN program_enrollments pe ON pe.patient_id=a.patient_id
 WHERE e.id=NEW.encounter_id AND pe.id=NEW.enrollment_id) THEN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='La atencion debe pertenecer al paciente de la inscripcion'; END IF;
END$$
DELIMITER ;

-- Pruebas del trigger exigido. Control programado, luego realizado; fuera, dentro y sin meta.
INSERT INTO program_controls(enrollment_id,scheduled_on,control_type,note)
VALUES(@enrollment_h,'2026-11-28','ENFERMERIA','Prueba del trigger de mediciones');
SET @trigger_control=LAST_INSERT_ID();
SET @measurement_count=(SELECT COUNT(*) FROM control_measurements);
-- ⚠️ ESPERADO: ERROR 1644 control aun programado.
CALL sp_cr_expect('INSERT INTO control_measurements(control_id,indicator,measured_value) VALUES(@trigger_control,''PRESION_SISTOLICA'',150)',1644,'control realizado');
CALL sp_cr_assert((SELECT COUNT(*)=@measurement_count FROM control_measurements),'AFTER INSERT rechazado revierte la medicion');
SELECT * FROM program_controls WHERE id=@trigger_control;
UPDATE program_controls SET status='REALIZADO',performed_at='2026-11-28 10:00:00' WHERE id=@trigger_control;
SET @alert_count=(SELECT COUNT(*) FROM program_alerts);
INSERT INTO control_measurements(control_id,indicator,measured_value) VALUES(@trigger_control,'PRESION_SISTOLICA',150);
SET @trigger_measurement=LAST_INSERT_ID();
CALL sp_cr_assert((SELECT COUNT(*)=@alert_count+1 FROM program_alerts),'Fuera de meta genera una alerta inmediata');
CALL sp_cr_assert((SELECT COUNT(*)=1 FROM program_alerts WHERE measurement_id=@trigger_measurement
 AND created_at='2026-11-28 10:00:00' AND status='ABIERTA'),'Alerta ligada a medicion con fecha del control');
INSERT INTO control_measurements(control_id,indicator,measured_value) VALUES(@trigger_control,'PRESION_DIASTOLICA',89);
CALL sp_cr_assert((SELECT COUNT(*)=@alert_count+1 FROM program_alerts),'Limite inclusivo no genera alerta');
INSERT INTO control_measurements(control_id,indicator,measured_value) VALUES(@trigger_control,'GLUCOSA_AYUNAS',200);
CALL sp_cr_assert((SELECT COUNT(*)=@alert_count+1 FROM program_alerts),'Indicador sin meta no genera alerta');
SELECT pc.id AS control_id,m.indicator,m.measured_value,pa.alert_type,pa.created_at,pa.detail
FROM program_controls pc JOIN control_measurements m ON m.control_id=pc.id
LEFT JOIN program_alerts pa ON pa.measurement_id=m.id WHERE pc.id=@trigger_control ORDER BY m.id;
-- ⚠️ ESPERADO: ERROR 1644 no convertir a programado un control medido.
CALL sp_cr_expect('UPDATE program_controls SET status=''PROGRAMADO'',performed_at=NULL WHERE id=@trigger_control',1644,'con mediciones');

-- Control futuro: demuestra que la funcion no mira realizaciones de enero al consultar noviembre.
INSERT INTO program_controls(enrollment_id,scheduled_on,control_type,status,performed_at,note)
VALUES(@enrollment_d,'2027-01-07','ENFERMERIA','REALIZADO','2027-01-07 09:00:00','Caso historico para comparar fechas de referencia');
CALL sp_cr_assert(fn_dias_sin_control(@enrollment_d,'2026-11-30')=83,'Control posterior al corte no cuenta');

SET @cr_previous_scheduler=@@GLOBAL.event_scheduler;
SET GLOBAL event_scheduler=ON;
DROP EVENT IF EXISTS evt_alertar_sin_control_diario;
DELIMITER $$
CREATE EVENT evt_alertar_sin_control_diario
ON SCHEDULE EVERY 1 DAY STARTS CURRENT_TIMESTAMP + INTERVAL 2 SECOND
ON COMPLETION PRESERVE ENABLE
DO
BEGIN
 DECLARE v_cutoff DATE DEFAULT '2026-11-30';
 DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
 START TRANSACTION;
 UPDATE program_controls SET status='INCUMPLIDO'
 WHERE status='PROGRAMADO' AND scheduled_on<v_cutoff;
 INSERT INTO program_alerts(enrollment_id,alert_type,created_at,detail)
 SELECT pe.id,'SIN_CONTROL',TIMESTAMP(v_cutoff,'23:59:59'),
 CONCAT('Dias sin control: ',fn_dias_sin_control(pe.id,v_cutoff),'; intervalo: ',pe.interval_days,' dias')
 FROM program_enrollments pe WHERE pe.status='ACTIVA' AND pe.enrolled_on<=v_cutoff
 AND fn_dias_sin_control(pe.id,v_cutoff)>pe.interval_days
 AND NOT EXISTS(SELECT 1 FROM program_alerts pa WHERE pa.enrollment_id=pe.id AND pa.alert_type='SIN_CONTROL' AND pa.status='ABIERTA');
 COMMIT;
END$$
DELIMITER ;
SELECT SLEEP(4);
ALTER EVENT evt_alertar_sin_control_diario DISABLE;
CALL sp_cr_assert((SELECT COUNT(*)=0 FROM program_controls WHERE status='PROGRAMADO' AND scheduled_on<'2026-11-30'),'Evento marca controles vencidos como incumplidos');
CALL sp_cr_assert((SELECT COUNT(*)=1 FROM program_alerts WHERE enrollment_id=@never AND alert_type='SIN_CONTROL' AND status='ABIERTA'),'Evento detecta paciente que nunca vino');
CALL sp_cr_assert((SELECT COUNT(*)=1 FROM program_alerts WHERE enrollment_id=@overdue AND alert_type='SIN_CONTROL' AND status='ABIERTA'),'Evento detecta paciente con ultimo control antiguo');
SET @overdue_alert_count=(SELECT COUNT(*) FROM program_alerts WHERE alert_type='SIN_CONTROL');
ALTER EVENT evt_alertar_sin_control_diario
ON SCHEDULE EVERY 1 DAY STARTS CURRENT_TIMESTAMP + INTERVAL 2 SECOND ENABLE;
SELECT SLEEP(4);
ALTER EVENT evt_alertar_sin_control_diario DISABLE;
CALL sp_cr_assert((SELECT COUNT(*)=@overdue_alert_count FROM program_alerts WHERE alert_type='SIN_CONTROL'),'Segunda ejecucion no duplica alertas SIN_CONTROL');
CALL sp_cr_assert((SELECT status='DISABLED' FROM information_schema.events
 WHERE event_schema=DATABASE() AND event_name='evt_alertar_sin_control_diario'),'Evento de prueba deshabilitado');
SELECT pe.id AS inscripcion,p.document_number,pa.alert_type,pa.status,pa.detail
FROM program_alerts pa JOIN program_enrollments pe ON pe.id=pa.enrollment_id JOIN patients p ON p.id=pe.patient_id
WHERE pa.alert_type='SIN_CONTROL' ORDER BY pe.id;
SET GLOBAL event_scheduler=@cr_previous_scheduler;

/* 5. DCL */
DROP USER IF EXISTS 'enfermera_medicita'@'localhost';
DROP ROLE IF EXISTS 'rol_enfermeria_cronicos';
CREATE ROLE 'rol_enfermeria_cronicos';
CREATE USER 'enfermera_medicita'@'localhost' IDENTIFIED BY 'Cronicos_Practica_2026!';
GRANT 'rol_enfermeria_cronicos' TO 'enfermera_medicita'@'localhost';
SET DEFAULT ROLE 'rol_enfermeria_cronicos' TO 'enfermera_medicita'@'localhost';
GRANT SELECT ON medicita_ips.program_goals TO 'rol_enfermeria_cronicos';
GRANT SELECT ON medicita_ips.program_enrollments TO 'rol_enfermeria_cronicos';
GRANT SELECT ON medicita_ips.program_controls TO 'rol_enfermeria_cronicos';
GRANT SELECT ON medicita_ips.control_measurements TO 'rol_enfermeria_cronicos';
GRANT SELECT ON medicita_ips.program_alerts TO 'rol_enfermeria_cronicos';
-- INSERT por columnas: se programa con estado por defecto; no se permite inventar ids.
GRANT INSERT(enrollment_id,scheduled_on,control_type,encounter_id,note),UPDATE(status,performed_at,note)
 ON medicita_ips.program_controls TO 'rol_enfermeria_cronicos';
GRANT INSERT(control_id,indicator,measured_value) ON medicita_ips.control_measurements TO 'rol_enfermeria_cronicos';
GRANT UPDATE(status,managed_at,management_note) ON medicita_ips.program_alerts TO 'rol_enfermeria_cronicos';
GRANT SELECT(id,first_name,last_name) ON medicita_ips.patients TO 'rol_enfermeria_cronicos';
GRANT SELECT(id,first_name,last_name) ON medicita_ips.doctors TO 'rol_enfermeria_cronicos';
GRANT SELECT(patient_id,phone_number,is_primary) ON medicita_ips.patient_phones TO 'rol_enfermeria_cronicos';
GRANT EXECUTE ON PROCEDURE medicita_ips.sp_inscribir_paciente_cronico TO 'rol_enfermeria_cronicos';
GRANT EXECUTE ON FUNCTION medicita_ips.fn_dias_sin_control TO 'rol_enfermeria_cronicos';
SHOW GRANTS FOR 'enfermera_medicita'@'localhost' USING 'rol_enfermeria_cronicos';
-- La cuenta de enfermeria no recibe acceso a los auxiliares de prueba ni a tablas clinicas o financieras.
DROP PROCEDURE IF EXISTS sp_cr_expect;
DROP PROCEDURE IF EXISTS sp_cr_assert;
SELECT 'EXAMEN_CRONICOS_OK' AS resultado,
 (SELECT COUNT(*) FROM program_goals) AS metas,
 (SELECT COUNT(*) FROM program_enrollments) AS inscripciones,
 (SELECT COUNT(*) FROM program_controls) AS controles,
 (SELECT COUNT(*) FROM control_measurements) AS mediciones,
 (SELECT COUNT(*) FROM program_alerts) AS alertas;

-- EVIDENCIA DCL REAL (MySQL 26.10, conexiones independientes):
-- Leer cinco tablas | enfermera_medicita | esperado=0 | obtenido=0 | OK
-- SQL: SELECT COUNT(*) FROM program_goals;SELECT COUNT(*) FROM program_enrollments;SELECT COUNT(*) FROM program_controls;SELECT COUNT(*) FROM control_measurements;SELECT COUNT(*) FROM program_alerts;
-- 10
-- 14
-- 31
-- 36
-- 16
-- 
-- 
-- Leer nombres y telefonos | enfermera_medicita | esperado=0 | obtenido=0 | OK
-- SQL: SELECT p.first_name,p.last_name,ph.phone_number FROM patients p LEFT JOIN patient_phones ph ON ph.patient_id=p.id LIMIT 2;
-- Paciente 01	Académico	3000000001
-- Paciente 01	Académico	3100000001
-- 
-- 
-- Usar funcion | enfermera_medicita | esperado=0 | obtenido=0 | OK
-- SQL: SELECT fn_dias_sin_control(1,'2026-11-30');
-- 2
-- 
-- 
-- Programar, realizar y medir con alerta dentro de transaccion reversible | enfermera_medicita | esperado=0 | obtenido=0 | OK
-- SQL: START TRANSACTION;INSERT INTO program_controls(enrollment_id,scheduled_on,control_type,note) VALUES(1,'2027-01-15','ENFERMERIA','Prueba DCL reversible');SET @c=LAST_INSERT_ID();UPDATE program_controls SET status='REALIZADO',performed_at='2027-01-15 09:00:00' WHERE id=@c;INSERT INTO control_measurements(control_id,indicator,measured_value) VALUES(@c,'PRESION_SISTOLICA',180);SELECT COUNT(*) FROM program_alerts WHERE measurement_id=LAST_INSERT_ID();ROLLBACK;
-- 1
-- 
-- 
-- Gestionar una alerta con nota y fecha | enfermera_medicita | esperado=0 | obtenido=0 | OK
-- SQL: START TRANSACTION;SET @a=(SELECT MIN(id) FROM program_alerts WHERE status='ABIERTA');UPDATE program_alerts SET status='GESTIONADA',managed_at='2026-12-01 10:00:00',management_note='Llamada de prueba' WHERE id=@a;SELECT status FROM program_alerts WHERE id=@a;ROLLBACK;
-- GESTIONADA
-- 
-- 
-- No leer document_number | enfermera_medicita | esperado=1143 | obtenido=1143 | OK
-- SQL: SELECT document_number FROM patients LIMIT 1;
-- 
-- ERROR 1143 (42000) at line 1: SELECT command denied to user 'enfermera_medicita'@'localhost' for column 'document_number' in table 'patients'
-- 
-- No leer address | enfermera_medicita | esperado=1143 | obtenido=1143 | OK
-- SQL: SELECT address FROM patients LIMIT 1;
-- 
-- ERROR 1143 (42000) at line 1: SELECT command denied to user 'enfermera_medicita'@'localhost' for column 'address' in table 'patients'
-- 
-- No leer email | enfermera_medicita | esperado=1143 | obtenido=1143 | OK
-- SQL: SELECT email FROM patients LIMIT 1;
-- 
-- ERROR 1143 (42000) at line 1: SELECT command denied to user 'enfermera_medicita'@'localhost' for column 'email' in table 'patients'
-- 
-- No borrar alertas | enfermera_medicita | esperado=1142 | obtenido=1142 | OK
-- SQL: DELETE FROM program_alerts WHERE id=-1;
-- 
-- ERROR 1142 (42000) at line 1: DELETE command denied to user 'enfermera_medicita'@'localhost' for table 'program_alerts'
-- 
-- No cambiar metas | enfermera_medicita | esperado=1142 | obtenido=1142 | OK
-- SQL: UPDATE program_goals SET maximum_value=200 WHERE id=-1;
-- 
-- ERROR 1142 (42000) at line 1: UPDATE command denied to user 'enfermera_medicita'@'localhost' for table 'program_goals'
-- 
-- No leer facturacion | enfermera_medicita | esperado=1142 | obtenido=1142 | OK
-- SQL: SELECT * FROM invoices LIMIT 1;
-- 
-- ERROR 1142 (42000) at line 1: SELECT command denied to user 'enfermera_medicita'@'localhost' for table 'invoices'
-- 
-- No leer diagnosticos | enfermera_medicita | esperado=1142 | obtenido=1142 | OK
-- SQL: SELECT * FROM encounter_diagnoses LIMIT 1;
-- 
-- ERROR 1142 (42000) at line 1: SELECT command denied to user 'enfermera_medicita'@'localhost' for table 'encounter_diagnoses'
-- 
-- No insertar inscripciones directamente | enfermera_medicita | esperado=1142 | obtenido=1142 | OK
-- SQL: INSERT INTO program_enrollments(patient_id,program,doctor_id,enrolled_on,interval_days) VALUES(-1,'HIPERTENSION',-1,'2026-11-30',30);
-- 
-- ERROR 1142 (42000) at line 1: INSERT command denied to user 'enfermera_medicita'@'localhost' for table 'program_enrollments'
-- 
-- No reasignar controles | enfermera_medicita | esperado=1143 | obtenido=1143 | OK
-- SQL: UPDATE program_controls SET enrollment_id=-1 WHERE id=-1;
-- 
-- ERROR 1143 (42000) at line 1: UPDATE command denied to user 'enfermera_medicita'@'localhost' for column 'enrollment_id' in table 'program_controls'
-- 
-- No cambiar detalle de alerta | enfermera_medicita | esperado=1143 | obtenido=1143 | OK
-- SQL: UPDATE program_alerts SET detail='Alterado' WHERE id=-1;
-- 
-- ERROR 1143 (42000) at line 1: UPDATE command denied to user 'enfermera_medicita'@'localhost' for column 'detail' in table 'program_alerts'
-- 
-- No alterar mediciones | enfermera_medicita | esperado=1142 | obtenido=1142 | OK
-- SQL: UPDATE control_measurements SET measured_value=99 WHERE id=-1;
-- 
-- ERROR 1142 (42000) at line 1: UPDATE command denied to user 'enfermera_medicita'@'localhost' for table 'control_measurements'
-- 
-- No ejecutar rutinas ajenas | enfermera_medicita | esperado=1370 | obtenido=1370 | OK
-- SQL: CALL sp_reporte_produccion('2026-11-01','2026-11-30');
-- 
-- ERROR 1370 (42000) at line 1: execute command denied to user 'enfermera_medicita'@'localhost' for routine 'medicita_ips.sp_reporte_produccion'
-- 
-- Inscripcion por procedimiento alcanza validacion | enfermera_medicita | esperado=1644 | obtenido=1644 | OK
-- SQL: CALL sp_inscribir_paciente_cronico(-1,'HIPERTENSION',1,'2026-11-30',30,@id);
-- 
-- ERROR 1644 (45000) at line 1: El paciente no existe
-- 
-- Fallo del segundo INSERT revierte inscripcion mediante enfermeria | enfermera_medicita | esperado=1644 | obtenido=1644 | OK
-- SQL: CALL sp_inscribir_paciente_cronico(20,'HIPERTENSION',1,'2026-10-06',30,@id);
-- 
-- ERROR 1644 (45000) at line 1: Fallo simulado al crear primer control
-- SHOW GRANTS con rol, salida real:
-- Grants for enfermera_medicita@localhost
-- GRANT USAGE ON *.* TO `enfermera_medicita`@`localhost`
-- GRANT SELECT, INSERT (`control_id`, `indicator`, `measured_value`) ON `medicita_ips`.`control_measurements` TO `enfermera_medicita`@`localhost`
-- GRANT SELECT (`first_name`, `id`, `last_name`) ON `medicita_ips`.`doctors` TO `enfermera_medicita`@`localhost`
-- GRANT SELECT (`is_primary`, `patient_id`, `phone_number`) ON `medicita_ips`.`patient_phones` TO `enfermera_medicita`@`localhost`
-- GRANT SELECT (`first_name`, `id`, `last_name`) ON `medicita_ips`.`patients` TO `enfermera_medicita`@`localhost`
-- GRANT SELECT, UPDATE (`managed_at`, `management_note`, `status`) ON `medicita_ips`.`program_alerts` TO `enfermera_medicita`@`localhost`
-- GRANT SELECT, INSERT (`control_type`, `encounter_id`, `enrollment_id`, `note`, `scheduled_on`), UPDATE (`note`, `performed_at`, `status`) ON `medicita_ips`.`program_controls` TO `enfermera_medicita`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`program_enrollments` TO `enfermera_medicita`@`localhost`
-- GRANT SELECT ON `medicita_ips`.`program_goals` TO `enfermera_medicita`@`localhost`
-- GRANT EXECUTE ON PROCEDURE `medicita_ips`.`sp_inscribir_paciente_cronico` TO `enfermera_medicita`@`localhost`
-- GRANT EXECUTE ON FUNCTION `medicita_ips`.`fn_dias_sin_control` TO `enfermera_medicita`@`localhost`
-- GRANT `rol_enfermeria_cronicos`@`%` TO `enfermera_medicita`@`localhost`
-- 
-- Limpieza opcional, ejecutar solo despues de revisar los permisos. No se borra el programa.
-- DROP USER IF EXISTS 'enfermera_medicita'@'localhost';
-- DROP ROLE IF EXISTS 'rol_enfermeria_cronicos';
