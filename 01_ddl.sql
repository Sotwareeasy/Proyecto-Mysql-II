DROP DATABASE IF EXISTS medicita_ips;
-- Reinicio destructivo expresamente requerido por el ejercicio. Usar solo en entorno académico.
CREATE DATABASE medicita_ips;
-- MediCita IPS | 01 DDL
-- MySQL 8.0.16+ / 8.4 LTS. Datos académicos ficticios.
-- 44 tablas normalizadas. Sin CHARACTER SET, COLLATE ni nombres de FK. InnoDB aporta transacciones y bloqueos.
USE medicita_ips;
SET SESSION sql_mode='STRICT_TRANS_TABLES,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION';
SET SESSION time_zone='-05:00';

-- Catálogo de identificación; el número solo es único dentro de su tipo.
CREATE TABLE document_types (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  code VARCHAR(15) NOT NULL UNIQUE, name VARCHAR(80) NOT NULL UNIQUE
) ENGINE=InnoDB;

-- Paciente; correo opcional, teléfonos en tabla independiente por 1FN.
CREATE TABLE patients (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  document_type_id BIGINT NOT NULL, document_number VARCHAR(30) NOT NULL,
 first_name VARCHAR(80) NOT NULL, last_name VARCHAR(80) NOT NULL, birth_date DATE NOT NULL,
 sex ENUM('FEMENINO','MASCULINO','INTERSEXUAL','NO_INFORMA') NOT NULL,
 address VARCHAR(180) NOT NULL, city VARCHAR(80) NOT NULL, email VARCHAR(150),
 UNIQUE(document_type_id,document_number), FOREIGN KEY(document_type_id) REFERENCES document_types(id)
) ENGINE=InnoDB;

-- UNIQUE sobre columna generada permite como máximo un teléfono principal sin sexto trigger. El alta exige uno.
CREATE TABLE patient_phones (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  patient_id BIGINT NOT NULL, phone_number VARCHAR(25) NOT NULL, is_primary BOOLEAN NOT NULL DEFAULT FALSE CHECK(is_primary IN(0,1)),
 primary_patient_id BIGINT GENERATED ALWAYS AS (CASE WHEN is_primary THEN patient_id ELSE NULL END) STORED UNIQUE,
 UNIQUE(patient_id,phone_number), FOREIGN KEY(patient_id) REFERENCES patients(id)
) ENGINE=InnoDB;

-- Varios contactos de emergencia por paciente.
CREATE TABLE emergency_contacts (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  patient_id BIGINT NOT NULL, full_name VARCHAR(160) NOT NULL, relationship VARCHAR(60) NOT NULL, phone_number VARCHAR(25) NOT NULL,
 FOREIGN KEY(patient_id) REFERENCES patients(id)
) ENGINE=InnoDB;

-- Aseguradoras; datos ficticios para evitar atribuir convenios reales.
CREATE TABLE insurers (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  code VARCHAR(20) NOT NULL UNIQUE, name VARCHAR(150) NOT NULL UNIQUE, is_active BOOLEAN NOT NULL DEFAULT TRUE CHECK(is_active IN(0,1))
) ENGINE=InnoDB;

-- Cuatro planes cerrados; excepción justificada al mínimo de diez filas.
CREATE TABLE plans (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  code VARCHAR(20) NOT NULL UNIQUE, name VARCHAR(80) NOT NULL,
 copay_percent DECIMAL(5,2) NOT NULL CHECK(copay_percent BETWEEN 0 AND 100),
 CHECK(code IN('CONTRIBUTIVO','SUBSIDIADO','PREPAGADA','PARTICULAR')),
 CHECK(code <> 'PARTICULAR' OR copay_percent=100)
) ENGINE=InnoDB;

-- Historial por intervalos inclusivos sin solapamiento; is_active es mantenimiento, no borra cobertura histórica.
CREATE TABLE patient_affiliations (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  patient_id BIGINT NOT NULL, insurer_id BIGINT NOT NULL, plan_id BIGINT NOT NULL,
 start_date DATE NOT NULL, end_date DATE, is_active BOOLEAN NOT NULL DEFAULT TRUE CHECK(is_active IN(0,1)),
 CHECK(end_date IS NULL OR end_date>=start_date), UNIQUE(patient_id,start_date),
 FOREIGN KEY(patient_id) REFERENCES patients(id), FOREIGN KEY(insurer_id) REFERENCES insurers(id), FOREIGN KEY(plan_id) REFERENCES plans(id),
 INDEX(patient_id,start_date,end_date)
) ENGINE=InnoDB;

-- Profesionales identificados por registro médico único.
CREATE TABLE doctors (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  medical_license VARCHAR(30) NOT NULL UNIQUE, first_name VARCHAR(80) NOT NULL, last_name VARCHAR(80) NOT NULL,
 email VARCHAR(150) NOT NULL UNIQUE, is_active BOOLEAN NOT NULL DEFAULT TRUE CHECK(is_active IN(0,1))
) ENGINE=InnoDB;

-- Especialidades independientes de las sedes.
CREATE TABLE specialties (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  code VARCHAR(15) NOT NULL UNIQUE, name VARCHAR(100) NOT NULL UNIQUE
) ENGINE=InnoDB;

-- Relación N:M médico-especialidad; descomposición en 4FN.
CREATE TABLE doctor_specialties (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  doctor_id BIGINT NOT NULL, specialty_id BIGINT NOT NULL, UNIQUE(doctor_id,specialty_id),
 FOREIGN KEY(doctor_id) REFERENCES doctors(id), FOREIGN KEY(specialty_id) REFERENCES specialties(id)
) ENGINE=InnoDB;

-- Las cuatro sedes expresamente fijadas por el negocio.
CREATE TABLE branches (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  code VARCHAR(15) NOT NULL UNIQUE, name VARCHAR(100) NOT NULL UNIQUE, city VARCHAR(80) NOT NULL, address VARCHAR(180) NOT NULL
) ENGINE=InnoDB;

-- El número de consultorio se repite entre sedes, no dentro de una sede.
CREATE TABLE consulting_rooms (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  branch_id BIGINT NOT NULL, room_number VARCHAR(20) NOT NULL, UNIQUE(branch_id,room_number),
 FOREIGN KEY(branch_id) REFERENCES branches(id)
) ENGINE=InnoDB;

-- Relación N:M médico-sede, separada de especialidades.
CREATE TABLE doctor_branches (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  doctor_id BIGINT NOT NULL, branch_id BIGINT NOT NULL, UNIQUE(doctor_id,branch_id),
 FOREIGN KEY(doctor_id) REFERENCES doctors(id), FOREIGN KEY(branch_id) REFERENCES branches(id)
) ENGINE=InnoDB;

-- Horario semanal: 0 lunes a 6 domingo; procedimientos verifican sede y solapamientos.
CREATE TABLE doctor_schedules (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  doctor_id BIGINT NOT NULL, consulting_room_id BIGINT NOT NULL,
 weekday TINYINT NOT NULL CHECK(weekday BETWEEN 0 AND 6), start_time TIME NOT NULL, end_time TIME NOT NULL,
 CHECK(end_time>start_time), UNIQUE(doctor_id,weekday,start_time),
 FOREIGN KEY(doctor_id) REFERENCES doctors(id), FOREIGN KEY(consulting_room_id) REFERENCES consulting_rooms(id)
) ENGINE=InnoDB;

-- Novedades por intervalo semiabierto [inicio,fin); cualquier intersección impide agendar.
CREATE TABLE doctor_absences (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  doctor_id BIGINT NOT NULL, reason ENUM('VACACIONES','INCAPACIDAD','CAPACITACION') NOT NULL,
 starts_at DATETIME NOT NULL, ends_at DATETIME NOT NULL, CHECK(ends_at>starts_at),
 FOREIGN KEY(doctor_id) REFERENCES doctors(id), INDEX(doctor_id,starts_at,ends_at)
) ENGINE=InnoDB;

-- Duración base del tipo; la cita conserva copia para no cambiar citas históricas.
CREATE TABLE appointment_types (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  code VARCHAR(20) NOT NULL UNIQUE, name VARCHAR(100) NOT NULL UNIQUE,
 duration_minutes SMALLINT NOT NULL CHECK(duration_minutes IN(20,30,40))
) ENGINE=InnoDB;

-- Lista controlada de motivos de cancelación.
CREATE TABLE cancellation_reasons (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  code VARCHAR(20) NOT NULL UNIQUE, name VARCHAR(100) NOT NULL UNIQUE
) ENGINE=InnoDB;

-- Responsable de negocio; username se vincula con USER() de MySQL, nunca con CURRENT_USER() del definer.
CREATE TABLE users (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  username VARCHAR(80) NOT NULL UNIQUE, display_name VARCHAR(160) NOT NULL,
 profile ENUM('RECEPCION','MEDICO','FACTURACION','AUDITOR','ADMIN','SISTEMA') NOT NULL, doctor_id BIGINT UNIQUE,
 CHECK((profile='MEDICO' AND doctor_id IS NOT NULL) OR (profile<>'MEDICO' AND doctor_id IS NULL)),
 FOREIGN KEY(doctor_id) REFERENCES doctors(id)
) ENGINE=InnoDB;

-- Agenda: especialidad acreditada por FK compuesta; duración histórica y motivo obligatorio por CHECK.
CREATE TABLE appointments (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  patient_id BIGINT NOT NULL, doctor_id BIGINT NOT NULL, specialty_id BIGINT NOT NULL,
 consulting_room_id BIGINT NOT NULL, appointment_type_id BIGINT NOT NULL,
 starts_at DATETIME NOT NULL, duration_minutes SMALLINT NOT NULL CHECK(duration_minutes IN(20,30,40)),
 ends_at DATETIME GENERATED ALWAYS AS (DATE_ADD(starts_at,INTERVAL duration_minutes MINUTE)) STORED,
 status ENUM('PROGRAMADA','CONFIRMADA','ATENDIDA','CANCELADA','NO_ASISTIO') NOT NULL DEFAULT 'PROGRAMADA',
 cancellation_reason_id BIGINT, changed_by BIGINT NOT NULL, changed_at DATETIME NOT NULL,
 CHECK((status='CANCELADA' AND cancellation_reason_id IS NOT NULL) OR (status<>'CANCELADA' AND cancellation_reason_id IS NULL)),
 FOREIGN KEY(patient_id) REFERENCES patients(id), FOREIGN KEY(doctor_id,specialty_id) REFERENCES doctor_specialties(doctor_id,specialty_id),
 FOREIGN KEY(consulting_room_id) REFERENCES consulting_rooms(id), FOREIGN KEY(appointment_type_id) REFERENCES appointment_types(id),
 FOREIGN KEY(cancellation_reason_id) REFERENCES cancellation_reasons(id), FOREIGN KEY(changed_by) REFERENCES users(id),
 INDEX(doctor_id,starts_at,ends_at), INDEX(consulting_room_id,starts_at,ends_at), INDEX(patient_id,starts_at)
) ENGINE=InnoDB;

-- Auditoría de cambios e inserción inicial explícita; nunca se modifica desde los roles operativos.
CREATE TABLE appointment_status_history (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  appointment_id BIGINT NOT NULL,
 previous_status ENUM('PROGRAMADA','CONFIRMADA','ATENDIDA','CANCELADA','NO_ASISTIO'),
 new_status ENUM('PROGRAMADA','CONFIRMADA','ATENDIDA','CANCELADA','NO_ASISTIO') NOT NULL,
 changed_at DATETIME NOT NULL, changed_by BIGINT NOT NULL, cancellation_reason_id BIGINT,
 CHECK(previous_status IS NULL OR previous_status<>new_status),
 CHECK((new_status='CANCELADA' AND cancellation_reason_id IS NOT NULL) OR (new_status<>'CANCELADA' AND cancellation_reason_id IS NULL)),
 FOREIGN KEY(appointment_id) REFERENCES appointments(id), FOREIGN KEY(changed_by) REFERENCES users(id), FOREIGN KEY(cancellation_reason_id) REFERENCES cancellation_reasons(id)
) ENGINE=InnoDB;

-- Un recordatorio por cita; el evento encola, un proveedor externo efectuaría el envío real.
CREATE TABLE reminders (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  appointment_id BIGINT NOT NULL, channel ENUM('SMS','CORREO','WHATSAPP') NOT NULL,
 status ENUM('PENDIENTE','ENVIADO','FALLIDO') NOT NULL DEFAULT 'PENDIENTE', scheduled_for DATE NOT NULL,
 sent_at DATETIME, error_message VARCHAR(250), UNIQUE(appointment_id),
 FOREIGN KEY(appointment_id) REFERENCES appointments(id)
) ENGINE=InnoDB;

-- Una encuesta por cita atendida; procedimiento valida el estado y fecha.
CREATE TABLE satisfaction_surveys (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  appointment_id BIGINT NOT NULL UNIQUE, rating TINYINT NOT NULL CHECK(rating BETWEEN 1 AND 5),
 comment VARCHAR(500), answered_at DATETIME NOT NULL, FOREIGN KEY(appointment_id) REFERENCES appointments(id)
) ENGINE=InnoDB;

-- Una atención por cita; alta transaccional junto con diagnóstico principal y cambio a ATENDIDA.
CREATE TABLE encounters (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  appointment_id BIGINT NOT NULL UNIQUE, attended_at DATETIME NOT NULL, notes TEXT,
 FOREIGN KEY(appointment_id) REFERENCES appointments(id)
) ENGINE=InnoDB;

-- Una toma por atención; CHECK también protege UPDATE. El trigger requerido mejora el mensaje del INSERT.
CREATE TABLE vital_signs (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  encounter_id BIGINT NOT NULL UNIQUE,
 systolic SMALLINT NOT NULL CHECK(systolic BETWEEN 60 AND 260), diastolic SMALLINT NOT NULL CHECK(diastolic BETWEEN 30 AND 160),
 heart_rate SMALLINT NOT NULL CHECK(heart_rate BETWEEN 20 AND 250), temperature DECIMAL(4,1) NOT NULL CHECK(temperature BETWEEN 30 AND 45),
 weight_kg DECIMAL(6,2) NOT NULL CHECK(weight_kg>0 AND weight_kg<=500), height_cm DECIMAL(5,2) NOT NULL CHECK(height_cm>0 AND height_cm<=260),
 measured_at DATETIME NOT NULL, CHECK(diastolic<systolic), FOREIGN KEY(encounter_id) REFERENCES encounters(id)
) ENGINE=InnoDB;

-- Catálogo CIE-10.
CREATE TABLE diagnoses (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  code VARCHAR(10) NOT NULL UNIQUE, name VARCHAR(150) NOT NULL
) ENGINE=InnoDB;

-- Sin diagnóstico repetido y máximo un principal; el procedimiento garantiza mínimo uno.
CREATE TABLE encounter_diagnoses (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  encounter_id BIGINT NOT NULL, diagnosis_id BIGINT NOT NULL,
 is_primary BOOLEAN NOT NULL DEFAULT FALSE CHECK(is_primary IN(0,1)),
 primary_encounter_id BIGINT GENERATED ALWAYS AS (CASE WHEN is_primary THEN encounter_id ELSE NULL END) STORED UNIQUE,
 UNIQUE(encounter_id,diagnosis_id), FOREIGN KEY(encounter_id) REFERENCES encounters(id), FOREIGN KEY(diagnosis_id) REFERENCES diagnoses(id)
) ENGINE=InnoDB;

-- Un catálogo CUPS para consultas y procedimientos, sin duplicación de entidades.
CREATE TABLE services (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  cups_code VARCHAR(15) NOT NULL UNIQUE, name VARCHAR(150) NOT NULL, is_active BOOLEAN NOT NULL DEFAULT TRUE CHECK(is_active IN(0,1))
) ENGINE=InnoDB;

-- Servicios realmente prestados; origen único de los renglones de la factura.
CREATE TABLE encounter_services (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  encounter_id BIGINT NOT NULL, service_id BIGINT NOT NULL, quantity INT NOT NULL CHECK(quantity>0),
 UNIQUE(encounter_id,service_id), FOREIGN KEY(encounter_id) REFERENCES encounters(id), FOREIGN KEY(service_id) REFERENCES services(id)
) ENGINE=InnoDB;

-- Alergias por principio activo y no por marca comercial.
CREATE TABLE active_ingredients (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  code VARCHAR(20) NOT NULL UNIQUE, name VARCHAR(100) NOT NULL UNIQUE
) ENGINE=InnoDB;

-- Medicamento comercial; composición separada para admitir combinaciones.
CREATE TABLE medications (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  code VARCHAR(20) NOT NULL UNIQUE, name VARCHAR(150) NOT NULL, presentation VARCHAR(100) NOT NULL
) ENGINE=InnoDB;

-- Tabla 44 elegida: N:M medicamento-principio activo. Se comprueban todos sus componentes.
CREATE TABLE medication_active_ingredients (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  medication_id BIGINT NOT NULL, active_ingredient_id BIGINT NOT NULL,
 strength VARCHAR(60) NOT NULL, UNIQUE(medication_id,active_ingredient_id),
 FOREIGN KEY(medication_id) REFERENCES medications(id), FOREIGN KEY(active_ingredient_id) REFERENCES active_ingredients(id)
) ENGINE=InnoDB;

-- Antecedente alérgico por paciente y principio activo.
CREATE TABLE patient_allergies (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  patient_id BIGINT NOT NULL, active_ingredient_id BIGINT NOT NULL, recorded_at DATETIME NOT NULL, notes VARCHAR(250),
 UNIQUE(patient_id,active_ingredient_id), FOREIGN KEY(patient_id) REFERENCES patients(id), FOREIGN KEY(active_ingredient_id) REFERENCES active_ingredients(id)
) ENGINE=InnoDB;

-- Una atención admite varias fórmulas, cada una con varios medicamentos.
CREATE TABLE prescriptions (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  encounter_id BIGINT NOT NULL, issued_at DATETIME NOT NULL, FOREIGN KEY(encounter_id) REFERENCES encounters(id)
) ENGINE=InnoDB;

-- Detalle inmutable para roles operativos; trigger impide alergia a cualquier componente.
CREATE TABLE prescription_items (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  prescription_id BIGINT NOT NULL, medication_id BIGINT NOT NULL,
 dose VARCHAR(80) NOT NULL, frequency VARCHAR(80) NOT NULL, days SMALLINT NOT NULL CHECK(days BETWEEN 1 AND 365),
 UNIQUE(prescription_id,medication_id), FOREIGN KEY(prescription_id) REFERENCES prescriptions(id), FOREIGN KEY(medication_id) REFERENCES medications(id)
) ENGINE=InnoDB;

-- Rangos simplificados por examen según alcance académico, sin estratificar por edad o sexo.
CREATE TABLE lab_tests (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  code VARCHAR(20) NOT NULL UNIQUE, name VARCHAR(120) NOT NULL, unit VARCHAR(30) NOT NULL,
 reference_min DECIMAL(12,4) NOT NULL, reference_max DECIMAL(12,4) NOT NULL, CHECK(reference_max>reference_min)
) ENGINE=InnoDB;

-- Encabezado de orden de laboratorio.
CREATE TABLE lab_orders (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  encounter_id BIGINT NOT NULL, ordered_at DATETIME NOT NULL, FOREIGN KEY(encounter_id) REFERENCES encounters(id)
) ENGINE=InnoDB;

-- Exámenes solicitados en la orden.
CREATE TABLE lab_order_items (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  lab_order_id BIGINT NOT NULL, lab_test_id BIGINT NOT NULL, UNIQUE(lab_order_id,lab_test_id),
 FOREIGN KEY(lab_order_id) REFERENCES lab_orders(id), FOREIGN KEY(lab_test_id) REFERENCES lab_tests(id)
) ENGINE=InnoDB;

-- Copia histórica de unidad y rango; alerta calculada, sin depender de cambios futuros del catálogo.
CREATE TABLE lab_results (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  lab_order_item_id BIGINT NOT NULL UNIQUE, result_value DECIMAL(12,4) NOT NULL,
 unit VARCHAR(30) NOT NULL, reference_min DECIMAL(12,4) NOT NULL, reference_max DECIMAL(12,4) NOT NULL,
 is_abnormal BOOLEAN GENERATED ALWAYS AS (result_value<reference_min OR result_value>reference_max) STORED,
 resulted_at DATETIME NOT NULL, CHECK(reference_max>reference_min), FOREIGN KEY(lab_order_item_id) REFERENCES lab_order_items(id)
) ENGINE=InnoDB;

-- Tarifas temporales por servicio y plan; evitar solapamiento requiere procedimiento con bloqueo.
CREATE TABLE service_rates (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  service_id BIGINT NOT NULL, plan_id BIGINT NOT NULL, valid_from DATE NOT NULL, valid_to DATE,
 price DECIMAL(12,2) NOT NULL CHECK(price>0), CHECK(valid_to IS NULL OR valid_to>valid_from),
 UNIQUE(service_id,plan_id,valid_from), FOREIGN KEY(service_id) REFERENCES services(id), FOREIGN KEY(plan_id) REFERENCES plans(id),
 INDEX(service_id,plan_id,valid_from,valid_to)
) ENGINE=InnoDB;

-- Factura conserva plan, aseguradora, copago e importes del día de la atención; anulación sin refacturar.
CREATE TABLE invoices (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  encounter_id BIGINT NOT NULL UNIQUE, insurer_id BIGINT, plan_id BIGINT NOT NULL,
 issued_at DATETIME NOT NULL, total DECIMAL(12,2) NOT NULL CHECK(total>0),
 copay_percent DECIMAL(5,2) NOT NULL CHECK(copay_percent BETWEEN 0 AND 100),
 patient_amount DECIMAL(12,2) NOT NULL CHECK(patient_amount>=0), insurer_amount DECIMAL(12,2) NOT NULL CHECK(insurer_amount>=0),
 status ENUM('PENDIENTE','PARCIAL','PAGADA','VENCIDA','ANULADA') NOT NULL DEFAULT 'PENDIENTE',
 voided_at DATETIME, void_reason VARCHAR(250), CHECK(total=patient_amount+insurer_amount),
 CHECK(insurer_id IS NOT NULL OR (copay_percent=100 AND insurer_amount=0)),
 CHECK(patient_amount=ROUND(total*copay_percent/100,2)),
 CHECK((status='ANULADA' AND voided_at IS NOT NULL AND void_reason IS NOT NULL AND CHAR_LENGTH(TRIM(void_reason))>0) OR (status<>'ANULADA' AND voided_at IS NULL AND void_reason IS NULL)),
 FOREIGN KEY(encounter_id) REFERENCES encounters(id), FOREIGN KEY(insurer_id) REFERENCES insurers(id), FOREIGN KEY(plan_id) REFERENCES plans(id)
) ENGINE=InnoDB;

-- Precio copiado, nunca leído de la tarifa actual para reconstruir el total histórico.
CREATE TABLE invoice_items (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  invoice_id BIGINT NOT NULL, service_id BIGINT NOT NULL, quantity INT NOT NULL CHECK(quantity>0),
 unit_price DECIMAL(12,2) NOT NULL CHECK(unit_price>0), line_total DECIMAL(12,2) GENERATED ALWAYS AS (quantity*unit_price) STORED,
 UNIQUE(invoice_id,service_id), FOREIGN KEY(invoice_id) REFERENCES invoices(id), FOREIGN KEY(service_id) REFERENCES services(id)
) ENGINE=InnoDB;

-- Medios diferenciados para conciliación de pagos.
CREATE TABLE payment_methods (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  code VARCHAR(20) NOT NULL UNIQUE, name VARCHAR(100) NOT NULL UNIQUE
) ENGINE=InnoDB;

-- Abono con pagador y referencia única; procedimiento bloquea factura y evita sobrepago por pagador.
CREATE TABLE payments (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  invoice_id BIGINT NOT NULL, payment_method_id BIGINT NOT NULL,
 payer ENUM('PACIENTE','ASEGURADORA') NOT NULL, amount DECIMAL(12,2) NOT NULL CHECK(amount>0),
 paid_at DATETIME NOT NULL, reference VARCHAR(80) NOT NULL UNIQUE,
 FOREIGN KEY(invoice_id) REFERENCES invoices(id), FOREIGN KEY(payment_method_id) REFERENCES payment_methods(id)
) ENGINE=InnoDB;

-- Resumen persistido por médico y mes de atención; anuladas excluidas del importe, atenciones conservadas.
CREATE TABLE monthly_production_summary (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  doctor_id BIGINT NOT NULL, month_start DATE NOT NULL CHECK(DAY(month_start)=1),
 encounter_count INT NOT NULL CHECK(encounter_count>=0), billed_total DECIMAL(12,2) NOT NULL CHECK(billed_total>=0),
 generated_at DATETIME NOT NULL, UNIQUE(doctor_id,month_start), FOREIGN KEY(doctor_id) REFERENCES doctors(id)
) ENGINE=InnoDB;
