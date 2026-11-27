-- MediCita IPS | 03 DQL
-- MySQL 8.0.16+ / 8.4 LTS. Datos académicos ficticios.
-- 30 consultas numeradas. Corte explícito al cierre del 30/11; dinero DECIMAL con dos decimales. Las CTE evitan duplicaciones y permiten rankings deterministas.
USE medicita_ips;
SET SESSION sql_mode='STRICT_TRANS_TABLES,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION';
SET SESSION time_zone='-05:00';

SET @cutoff_date=DATE('2026-11-30');
SET @cutoff_exclusive=TIMESTAMP('2026-12-01 00:00:00');

-- Q01 | Pacientes nacidos antes de 1960. Filtro y orden; de mayor a menor edad.
SELECT document_number AS documento,CONCAT(first_name,' ',last_name) AS nombre_completo,birth_date AS fecha_nacimiento FROM patients WHERE birth_date<'1960-01-01' ORDER BY birth_date,id;

-- Q02 | Médicos activos. Una tabla y orden por apellido.
SELECT CONCAT(first_name,' ',last_name) AS medico,medical_license AS registro_medico,email AS correo FROM doctors WHERE is_active ORDER BY last_name,first_name,id;

-- Q03 | Citas del 1 al 7 de diciembre completo. Límite superior exclusivo.
SELECT id,starts_at AS inicio,status AS estado FROM appointments WHERE starts_at>='2026-12-01' AND starts_at<'2026-12-08' ORDER BY starts_at,id;

-- Q04 | Exámenes en mg/dL. Filtro de una tabla.
SELECT name AS examen,unit AS unidad,reference_min AS minimo,reference_max AS maximo FROM lab_tests WHERE unit='mg/dL' ORDER BY name;

-- Q05 | Frecuencia de estados de citas. GROUP BY.
SELECT status AS estado,COUNT(*) AS cantidad FROM appointments GROUP BY status ORDER BY cantidad DESC,estado;

-- Q06 | Facturas de noviembre mayores a 150000. Fechas e importes.
SELECT id,issued_at AS fecha_emision,CAST(total AS DECIMAL(12,2)) AS total,status AS estado FROM invoices WHERE issued_at>='2026-11-01' AND issued_at<'2026-12-01' AND total>150000 ORDER BY total DESC,id;

-- Q07 | Pacientes sin correo. IS NULL.
SELECT document_number AS documento,CONCAT(first_name,' ',last_name) AS nombre_completo FROM patients WHERE email IS NULL ORDER BY id;

-- Q08 | Cinco servicios con mayor tarifa PARTICULAR vigente al corte. Excepción documentada: JOIN evita duplicar catálogos o fijar IDs mágicos.
SELECT s.cups_code AS codigo,s.name AS servicio,CAST(r.price AS DECIMAL(12,2)) AS tarifa FROM service_rates r JOIN services s ON s.id=r.service_id JOIN plans p ON p.id=r.plan_id WHERE p.code='PARTICULAR' AND r.valid_from<=@cutoff_date AND (r.valid_to IS NULL OR r.valid_to>=@cutoff_date) ORDER BY r.price DESC,s.cups_code LIMIT 5;

-- Q09 | Agenda del martes 1 de diciembre. JOIN de entidades.
SELECT TIME(a.starts_at) AS hora,CONCAT(p.first_name,' ',p.last_name) AS paciente,CONCAT(d.first_name,' ',d.last_name) AS medico,s.name AS especialidad,r.room_number AS consultorio,b.name AS sede FROM appointments a JOIN patients p ON p.id=a.patient_id JOIN doctors d ON d.id=a.doctor_id JOIN specialties s ON s.id=a.specialty_id JOIN consulting_rooms r ON r.id=a.consulting_room_id JOIN branches b ON b.id=r.branch_id WHERE a.starts_at>='2026-12-01' AND a.starts_at<'2026-12-02' ORDER BY a.starts_at,a.id;

-- Q10 | Afiliaciones vigentes al corte. Se usan fechas, no el indicador de mantenimiento.
SELECT CONCAT(p.first_name,' ',p.last_name) AS paciente,i.name AS aseguradora,pl.code AS plan,f.start_date AS inicio,f.end_date AS fin FROM patients p JOIN patient_affiliations f ON f.patient_id=p.id JOIN insurers i ON i.id=f.insurer_id JOIN plans pl ON pl.id=f.plan_id WHERE f.start_date<=@cutoff_date AND (f.end_date IS NULL OR f.end_date>=@cutoff_date) ORDER BY p.id;

-- Q11 | Combinaciones médico-especialidad-sede. JOIN de dos relaciones independientes; evidencia de 4FN.
SELECT CONCAT(d.first_name,' ',d.last_name) AS medico,s.name AS especialidad,b.name AS sede FROM doctors d JOIN doctor_specialties ds ON ds.doctor_id=d.id JOIN specialties s ON s.id=ds.specialty_id JOIN doctor_branches db ON db.doctor_id=d.id JOIN branches b ON b.id=db.branch_id ORDER BY d.id,s.name,b.name;

-- Q12 | Diagnóstico principal en atenciones de noviembre. JOIN y bandera principal.
SELECT e.attended_at AS fecha,CONCAT(p.first_name,' ',p.last_name) AS paciente,CONCAT(d.first_name,' ',d.last_name) AS medico,dx.code AS codigo,dx.name AS diagnostico FROM encounters e JOIN appointments a ON a.id=e.appointment_id JOIN patients p ON p.id=a.patient_id JOIN doctors d ON d.id=a.doctor_id JOIN encounter_diagnoses ed ON ed.encounter_id=e.id AND ed.is_primary JOIN diagnoses dx ON dx.id=ed.diagnosis_id WHERE e.attended_at>='2026-11-01' AND e.attended_at<'2026-12-01' ORDER BY e.attended_at,e.id;

-- Q13 | Fórmulas y todos sus principios activos. Un medicamento combinado produce una fila por componente.
SELECT rx.issued_at AS fecha,CONCAT(p.first_name,' ',p.last_name) AS paciente,CONCAT(d.first_name,' ',d.last_name) AS medico,m.name AS medicamento,ai.name AS principio_activo,ri.dose AS dosis,ri.frequency AS frecuencia,ri.days AS dias FROM prescriptions rx JOIN encounters e ON e.id=rx.encounter_id JOIN appointments a ON a.id=e.appointment_id JOIN patients p ON p.id=a.patient_id JOIN doctors d ON d.id=a.doctor_id JOIN prescription_items ri ON ri.prescription_id=rx.id JOIN medications m ON m.id=ri.medication_id JOIN medication_active_ingredients mi ON mi.medication_id=m.id JOIN active_ingredients ai ON ai.id=mi.active_ingredient_id ORDER BY rx.id,ri.id,ai.id;

-- Q14 | Resultados fuera del rango histórico del resultado. JOIN y columna calculada.
SELECT CONCAT(p.first_name,' ',p.last_name) AS paciente,t.name AS examen,r.result_value AS valor,r.unit AS unidad,r.reference_min AS minimo,r.reference_max AS maximo FROM lab_results r JOIN lab_order_items oi ON oi.id=r.lab_order_item_id JOIN lab_tests t ON t.id=oi.lab_test_id JOIN lab_orders o ON o.id=oi.lab_order_id JOIN encounters e ON e.id=o.encounter_id JOIN appointments a ON a.id=e.appointment_id JOIN patients p ON p.id=a.patient_id WHERE r.is_abnormal ORDER BY p.id,t.name;

-- Q15 | Cancelaciones según historial, conservando quién y cuándo. JOIN.
SELECT a.id AS cita,m.name AS motivo,u.display_name AS responsable,h.changed_at AS fecha FROM appointment_status_history h JOIN appointments a ON a.id=h.appointment_id JOIN cancellation_reasons m ON m.id=h.cancellation_reason_id JOIN users u ON u.id=h.changed_by WHERE h.new_status='CANCELADA' ORDER BY h.changed_at,a.id;

-- Q16 | Atenciones por especialidad y mes con tres o más. GROUP BY y HAVING.
SELECT s.name AS especialidad,DATE_FORMAT(e.attended_at,'%Y-%m') AS mes,COUNT(*) AS atenciones FROM encounters e JOIN appointments a ON a.id=e.appointment_id JOIN specialties s ON s.id=a.specialty_id GROUP BY s.id,s.name,DATE_FORMAT(e.attended_at,'%Y-%m') HAVING COUNT(*)>=3 ORDER BY mes,especialidad;

-- Q17 | Médicos activos sin citas en diciembre. LEFT JOIN anti-join; incluye canceladas como citas existentes.
SELECT d.medical_license AS registro,CONCAT(d.first_name,' ',d.last_name) AS medico FROM doctors d LEFT JOIN appointments a ON a.doctor_id=d.id AND a.starts_at>='2026-12-01' AND a.starts_at<'2027-01-01' WHERE d.is_active AND a.id IS NULL ORDER BY d.id;

-- Q18 | Inasistencia por sede, incluyendo canceladas en denominador. Corte al cierre del día.
SELECT b.name AS sede,CAST(100.0*SUM(a.status='NO_ASISTIO')/NULLIF(COUNT(a.id),0) AS DECIMAL(5,2)) AS porcentaje_inasistencia FROM branches b LEFT JOIN consulting_rooms r ON r.branch_id=b.id LEFT JOIN appointments a ON a.consulting_room_id=r.id AND a.starts_at<@cutoff_exclusive GROUP BY b.id,b.name ORDER BY porcentaje_inasistencia DESC,b.name;

-- Q19 | Cartera de la aseguradora: solo su obligación y sus abonos. Preagregación evita multiplicar montos. CTE necesaria aunque esté en bloque de agregación.
WITH paid AS (SELECT invoice_id,SUM(amount) AS paid_amount FROM payments WHERE payer='ASEGURADORA' AND paid_at<@cutoff_exclusive GROUP BY invoice_id) SELECT ins.name AS aseguradora,CAST(COALESCE(SUM(i.insurer_amount),0) AS DECIMAL(12,2)) AS total_facturado,CAST(COALESCE(SUM(p.paid_amount),0) AS DECIMAL(12,2)) AS total_abonado,CAST(COALESCE(SUM(i.insurer_amount-COALESCE(p.paid_amount,0)),0) AS DECIMAL(12,2)) AS saldo FROM insurers ins LEFT JOIN invoices i ON i.insurer_id=ins.id AND i.status<>'ANULADA' AND i.issued_at<@cutoff_exclusive LEFT JOIN paid p ON p.invoice_id=i.id GROUP BY ins.id,ins.name ORDER BY ins.name;

-- Q20 | Satisfacción media de médicos con dos o más encuestas. GROUP BY y HAVING.
SELECT CONCAT(d.first_name,' ',d.last_name) AS medico,CAST(AVG(s.rating) AS DECIMAL(3,2)) AS promedio,COUNT(*) AS encuestas FROM doctors d JOIN appointments a ON a.doctor_id=d.id JOIN satisfaction_surveys s ON s.appointment_id=a.id GROUP BY d.id,d.first_name,d.last_name HAVING COUNT(*)>=2 ORDER BY promedio DESC,d.id;

-- Q21 | Pacientes con más citas que el promedio de TODOS los pacientes, incluidos los de cero citas. Subconsulta.
SELECT p.document_number AS documento,CONCAT(p.first_name,' ',p.last_name) AS paciente,(SELECT COUNT(*) FROM appointments a WHERE a.patient_id=p.id) AS citas FROM patients p WHERE (SELECT COUNT(*) FROM appointments a WHERE a.patient_id=p.id)>(SELECT COUNT(*)*1.0/NULLIF((SELECT COUNT(*) FROM patients),0) FROM appointments) ORDER BY citas DESC,p.id;

-- Q22 | Médicos del paciente o pacientes con más atenciones. Subconsultas conservan empates.
SELECT d.medical_license AS registro,CONCAT(d.first_name,' ',d.last_name) AS medico FROM doctors d WHERE EXISTS(SELECT 1 FROM appointments a JOIN encounters e ON e.appointment_id=a.id WHERE a.doctor_id=d.id AND a.patient_id IN(SELECT patient_id FROM (SELECT a2.patient_id,COUNT(*) AS n FROM appointments a2 JOIN encounters e2 ON e2.appointment_id=a2.id GROUP BY a2.patient_id) counts WHERE n=(SELECT MAX(n) FROM (SELECT COUNT(*) AS n FROM appointments a3 JOIN encounters e3 ON e3.appointment_id=a3.id GROUP BY a3.patient_id) maxima))) ORDER BY d.id;

-- Q23 | Consultorios nunca usados. NOT EXISTS.
SELECT b.name AS sede,r.room_number AS consultorio FROM consulting_rooms r JOIN branches b ON b.id=r.branch_id WHERE NOT EXISTS(SELECT 1 FROM appointments a WHERE a.consulting_room_id=r.id) ORDER BY b.name,r.room_number;

-- Q24 | Pacientes alérgicos con fórmulas. EXISTS; la columna adicional permite comprobar que no hay conflicto.
SELECT p.document_number AS documento,CONCAT(p.first_name,' ',p.last_name) AS paciente,EXISTS(SELECT 1 FROM appointments a JOIN encounters e ON e.appointment_id=a.id JOIN prescriptions rx ON rx.encounter_id=e.id JOIN prescription_items ri ON ri.prescription_id=rx.id JOIN medication_active_ingredients mi ON mi.medication_id=ri.medication_id JOIN patient_allergies pa ON pa.patient_id=p.id AND pa.active_ingredient_id=mi.active_ingredient_id WHERE a.patient_id=p.id AND pa.recorded_at<=rx.issued_at) AS conflicto FROM patients p WHERE EXISTS(SELECT 1 FROM patient_allergies pa WHERE pa.patient_id=p.id) AND EXISTS(SELECT 1 FROM appointments a JOIN encounters e ON e.appointment_id=a.id JOIN prescriptions rx ON rx.encounter_id=e.id WHERE a.patient_id=p.id) ORDER BY p.id;

-- Q25 | Médico con más atenciones por especialidad. CTE y subconsulta correlacionada, incluidos empates.
WITH production AS (SELECT a.specialty_id,a.doctor_id,COUNT(*) AS n FROM appointments a JOIN encounters e ON e.appointment_id=a.id GROUP BY a.specialty_id,a.doctor_id) SELECT s.name AS especialidad,CONCAT(d.first_name,' ',d.last_name) AS medico,p.n AS atenciones FROM production p JOIN specialties s ON s.id=p.specialty_id JOIN doctors d ON d.id=p.doctor_id WHERE p.n=(SELECT MAX(p2.n) FROM production p2 WHERE p2.specialty_id=p.specialty_id) ORDER BY s.name,d.id;

-- Q26 | Facturas no anuladas superiores a la media de su aseguradora. Correlacionada; particulares agrupados con comparación NULL-safe.
SELECT i.id AS factura,i.insurer_id AS aseguradora,CAST(i.total AS DECIMAL(12,2)) AS total FROM invoices i WHERE i.status<>'ANULADA' AND i.total>(SELECT AVG(i2.total) FROM invoices i2 WHERE i2.status<>'ANULADA' AND i2.insurer_id<=>i.insurer_id) ORDER BY i.total DESC,i.id;

-- Q27 | Producción de noviembre por fecha de atención. Subconsulta en FROM; facturas anuladas excluidas.
SELECT b.name AS sede,CAST(COALESCE(p.amount,0) AS DECIMAL(12,2)) AS total_facturado,CAST(100.0*COALESCE(p.amount,0)/NULLIF((SELECT SUM(i2.total) FROM invoices i2 JOIN encounters e2 ON e2.id=i2.encounter_id WHERE i2.status<>'ANULADA' AND e2.attended_at>='2026-11-01' AND e2.attended_at<'2026-12-01'),0) AS DECIMAL(5,2)) AS participacion FROM branches b LEFT JOIN (SELECT r.branch_id,SUM(i.total) AS amount FROM invoices i JOIN encounters e ON e.id=i.encounter_id JOIN appointments a ON a.id=e.appointment_id JOIN consulting_rooms r ON r.id=a.consulting_room_id WHERE i.status<>'ANULADA' AND e.attended_at>='2026-11-01' AND e.attended_at<'2026-12-01' GROUP BY r.branch_id) p ON p.branch_id=b.id ORDER BY total_facturado DESC,b.id;

-- Q28 | Última cita hasta cierre del corte. Subconsulta correlacionada con desempate por id; conserva pacientes sin citas.
SELECT p.document_number AS documento,CONCAT(p.first_name,' ',p.last_name) AS paciente,a.starts_at AS ultima_cita,DATEDIFF(@cutoff_date,DATE(a.starts_at)) AS dias FROM patients p LEFT JOIN appointments a ON a.id=(SELECT a2.id FROM appointments a2 WHERE a2.patient_id=p.id AND a2.starts_at<@cutoff_exclusive ORDER BY a2.starts_at DESC,a2.id DESC LIMIT 1) ORDER BY p.id;

-- Q29 | Hipertensos cuya última sistólica al corte es al menos 140. EXISTS y selección correlacionada de última toma.
SELECT p.document_number AS documento,CONCAT(p.first_name,' ',p.last_name) AS paciente,v.systolic AS ultima_sistolica,v.measured_at AS fecha FROM patients p JOIN vital_signs v ON v.id=(SELECT v2.id FROM vital_signs v2 JOIN encounters e2 ON e2.id=v2.encounter_id JOIN appointments a2 ON a2.id=e2.appointment_id WHERE a2.patient_id=p.id AND v2.measured_at<@cutoff_exclusive ORDER BY v2.measured_at DESC,v2.id DESC LIMIT 1) WHERE v.systolic>=140 AND EXISTS(SELECT 1 FROM appointments a JOIN encounters e ON e.appointment_id=a.id JOIN encounter_diagnoses ed ON ed.encounter_id=e.id JOIN diagnoses dx ON dx.id=ed.diagnosis_id WHERE a.patient_id=p.id AND dx.code='I10' AND e.attended_at<@cutoff_exclusive) ORDER BY p.id;

-- Q30 | Tres diagnósticos más frecuentes por sede. CTE y ROW_NUMBER; empate resuelto por menor código CIE-10.
WITH counts AS (SELECT r.branch_id,dx.code,dx.name,COUNT(*) AS n FROM encounters e JOIN appointments a ON a.id=e.appointment_id JOIN consulting_rooms r ON r.id=a.consulting_room_id JOIN encounter_diagnoses ed ON ed.encounter_id=e.id JOIN diagnoses dx ON dx.id=ed.diagnosis_id GROUP BY r.branch_id,dx.id,dx.code,dx.name), ranked AS (SELECT *,ROW_NUMBER() OVER(PARTITION BY branch_id ORDER BY n DESC,code ASC) AS position FROM counts) SELECT b.name AS sede,r.code AS codigo,r.name AS diagnostico,r.n AS frecuencia,r.position AS posicion FROM ranked r JOIN branches b ON b.id=r.branch_id WHERE r.position<=3 ORDER BY b.name,r.position;
