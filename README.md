# MediCita IPS

Base de datos académica con **44 tablas**, validada usando **MySQL 26.10 Command Line Client** y MySQL Server 26.10.0.

## Entregables

| Archivo | Contenido |
| --- | --- |
| sql/01_ddl.sql | 44 tablas, claves, índices, CHECK y columnas calculadas. |
| sql/02_dml.sql | Datos ficticios, tres UPDATE, dos DELETE y cuatro errores comprobados. |
| sql/03_dql.sql | 30 consultas con propósito y técnica explicados. |
| sql/04_funciones.sql | Cinco funciones, características y pruebas. |
| sql/05_procedimientos.sql | Cinco procedimientos principales y 17 apoyos, con explicación. |
| sql/06_triggers.sql | Exactamente cinco triggers y pruebas positivas/negativas. |
| sql/07_eventos.sql | Exactamente cinco eventos, ejecución real e idempotencia. |
| sql/08_dcl.sql | Cinco roles, cinco usuarios, anulación, permisos y evidencia comentada. |
| docs/Decisiones_y_sustentacion_MediCita_IPS.docx | Documento para exponer las decisiones y sus justificaciones. |
| scripts/ | Validación reproducible e insumos del documento. |
| verificacion/ | Salidas reales, conteos y comprobaciones. |

## Ejecución en el cliente solicitado

Iniciar el cliente desde PowerShell con comandos locales habilitados y codificación UTF-8:

```powershell
& "C:\Program Files\MySQL\MySQL Server 26.10\bin\mysql.exe" --commands --default-character-set=utf8mb4 --host=127.0.0.1 --port=3306 --user=root --password
```

El cliente pedirá la contraseña. **En MySQL 26.10, SOURCE requiere --commands**, porque los comandos locales están desactivados por defecto. La opción y las rutas con espacios se verificaron con el cliente instalado. Dentro de mysql>, ejecutar los SOURCE en orden. **01_ddl.sql elimina y vuelve a crear medicita_ips**, como exige el ejercicio; ejecutar únicamente sobre la base académica. No modifica otras bases de negocio. 08_dcl.sql crea cuentas de práctica locales con prefijo medicita_.

```sql
SOURCE D:/Campusland/MediCita IPS/01_ddl.sql;
SOURCE D:/Campusland/MediCita IPS/02_dml.sql;
SOURCE D:/Campusland/MediCita IPS/03_dql.sql;
SOURCE D:/Campusland/MediCita IPS/04_funciones.sql;
SOURCE D:/Campusland/MediCita IPS/05_procedimientos.sql;
SOURCE D:/Campusland/MediCita IPS/06_triggers.sql;
SOURCE D:/Campusland/MediCita IPS/07_eventos.sql;
SOURCE D:/Campusland/MediCita IPS/08_dcl.sql;
```

Ajustar la ruta si se traslada el proyecto. Las sentencias fallidas esperadas son capturadas por auxiliares efímeros: se muestra ERROR_ESPERADO_OK y se continúa. Un fallo inesperado se vuelve a lanzar y detiene la validación. El error 1265 usa SQLSTATE 01000; por eso se capturan SQLEXCEPTION y SQLWARNING.

El instalador necesita permisos para base, rutinas, triggers, eventos, CREATE USER, CREATE ROLE y activar event_scheduler. El rol de aplicación rol_admin_bd recibe privilegios solamente sobre medicita_ips; no recibe esas facultades globales. Las contraseñas personales no se guardan en el repositorio. Las cuentas de demostración usan la contraseña explícitamente académica de 08_dcl.sql.

## Resultado de validación

- Ocho scripts ejecutados completos con código de salida 0.
- 31 comprobaciones positivas y 24 errores esperados verificados dentro del SQL.
- 17 pruebas de permisos en conexiones reales, con errores 1142, 1143 y 1370.
- 23 comprobaciones de integridad, identidad, privacidad y concurrencia.
- Las 30 consultas devuelven resultados; las 44 tablas cumplen sus mínimos.
- 177 citas, 120 atenciones y 120 facturas. Cinco eventos deshabilitados al terminar.

La prueba concurrente abre dos conexiones del usuario de recepción para reservar el mismo médico, consultorio y horario: solo una tiene éxito. La reserva temporal se elimina al finalizar la comprobación. Consultar verificacion/integridad.txt, permisos.txt, resultados_consultas.json y resultado_ejecucion.json.

El validador scripts/validar_proyecto.py invoca mysql.exe; no emula el motor. La opción --integrity ejecuta las comprobaciones cruzadas. Parámetros útiles: --client, --port, --user, --from-file, --to-file, --permissions y --integrity. La contraseña puede suministrarse en la variable de entorno de proceso MYSQL_PWD, sin almacenarla en el archivo. Suprimir esa variable al terminar.

## Reglas corroboradas

| Regla | Resultado | Evidencia | Decisión aplicada |
| --- | --- | --- | --- |
| RP-01 | Sí | Hernán, entrevista 2 | UNIQUE(document_type_id,document_number). |
| RP-02 | No | Hernán, entrevista 2 | Varios teléfonos; como máximo uno principal por estructura y uno obligatorio al dar de alta. |
| RP-03 | No | Marcela, entrevista 1 | Relación N:M doctor_specialties. |
| RP-04 | Sí | Marcela, entrevista 1 | Relación N:M doctor_branches, independiente de especialidades. |
| RP-05 | Sí | Hernán, entrevista 2 | Duración del tipo copiada en la cita. |
| RP-06 | Sí | Hernán, entrevista 2 | P3 bloquea médico y verifica cruces. |
| RP-07 | Sí | Marcela y Hernán | F5 y P3: intervalo completo, novedad y lugar correcto. |
| RP-08 | No | Hernán, entrevista 2 | Catálogo de motivo obligatorio; CHECK y P2. |
| RP-09 | Sí | Hernán, entrevista 2 | T3 conserva anterior, nuevo, momento y responsable. |
| RP-10 | No | Hernán, entrevista 2 | Historial sin períodos superpuestos por paciente. |
| RP-11 | Sí | Marcela, entrevista 1 | UNIQUE por atención/diagnóstico; principal único y alta transaccional obligatoria. |
| RP-12 | Sí | Marcela, entrevista 1 | T5 comprueba todos los componentes de la marca. |
| RP-13 | No | Liliana, entrevista 3 | Tarifa por servicio, plan y fecha; F3. |
| RP-14 | No | Liliana, entrevista 3 | T2 impide DELETE; sp_anular_factura conserva motivo y fecha. |
| RP-15 | Sí | Liliana, entrevista 3 | T4 pone PAGADA si la suma alcanza el total sin excederlo. |
| RA-01 | Añadida | Hernán, entrevista 2 | Un consultorio tampoco admite citas superpuestas; P3. |
| RA-02 | Añadida | Marcela, entrevista 1 | Especialidades y sedes independientes; descomposición en 4FN. |
| RA-03 | Añadida | Hernán, entrevista 2 | Sin cobertura a la fecha de atención, se factura PARTICULAR. |
| RA-04 | Añadida | Hernán, entrevista 2 | Encuesta única, 1–5 y solo después de atención. |
| RA-05 | Añadida | Liliana, entrevista 3 y sección 6 | Una factura por atención incluso después de anular. |
| RA-06 | Añadida | Marcela, entrevista 1 | Validar signos; conservar unidades y alertar laboratorio fuera de rango. |
| RA-07 | Añadida | Liliana, entrevista 3 | Copiar precio histórico, repartir copago y aceptar varios abonos. |
| RA-08 | Añadida | Hernán, entrevista 2 | Recordatorio previo con canal y resultado del envío. |
| RA-09 | Añadida | Sección 10 | Roles con mínimos privilegios y agenda filtrada por médico. |
| RA-10 | Añadida | Secciones 9 y 10 | Automatizar inasistencias, vencimientos y resumen; anular solo sin abonos. |

## Decisiones y excepciones justificadas

| ID | Situación | Solución elegida | Justificación |
| --- | --- | --- | --- |
| D01 | Cantidad de tablas | 44 tablas permanentes; medicamento–principio activo es N:M. | Un medicamento combinado puede causar alergia por cualquiera de sus componentes. La relación conserva normalización y evita duplicar la marca. |
| D02 | Mínimo de registros | Diez o más por tabla, excepto cuatro sedes y cuatro planes. | Los catálogos cerrados del negocio prevalecen sobre la regla genérica de carga. No se inventan seis planes. |
| D03 | Errores esperados y script completo | Rutinas temporales capturan MYSQL_ERRNO y comprueban el código. | Los comentarios no manejan errores. Un código diferente o ausencia de fallo detiene la prueba, y el error esperado permite continuar. ENUM 1265 requiere capturar también SQLWARNING. |
| D04 | Reglas preliminares incorrectas | Corregir RP02, RP03, RP08, RP10, RP13 y RP14 con las entrevistas. | El enunciado declara que esas reglas son hipótesis. La evidencia del negocio exige múltiples teléfonos/especialidades, motivo, afiliación única, tarifa temporal y anulación. |
| D05 | Cantidad de objetos | Cinco funciones, cinco triggers y cinco eventos; cinco procedimientos evaluados más apoyos operativos y anulación. | Conceder solo EXECUTE exige puntos de entrada para las operaciones clínicas, confirmaciones y pagos. Los apoyos no sustituyen P1–P5 y están identificados. |
| D06 | Agenda privada del médico | Vista con USER() y relación users.doctor_id; sin SELECT a appointments. | Los permisos de tabla no filtran filas. USER identifica la conexión original aun cuando la vista o rutina utiliza permisos de su definidor. |
| D07 | Privacidad del auditor | Permisos por columnas en patients y sin acceso a teléfonos/contactos. | Excluir documento y correo de patients sería insuficiente si las tablas de contacto siguieran abiertas. |
| D08 | Corte temporal | Cierre de 2026-11-30; límite exclusivo 2026-12-01 00:00:00 para citas. | Incluye todo el día 30 y evita depender de segundos o precisión fraccionaria. Los eventos académicos conservan fechas de negocio fijas. |
| D09 | Vigencias | Fechas de afiliación/tarifa inclusivas; fin NULL significa abierto. | Una cobertura que termina el 30 sigue vigente ese día. El siguiente intervalo inicia el 1. Se rechazan solapamientos mediante bloqueos y procedimientos. |
| D10 | Horario y lugar | La función verifica disponibilidad; P3 verifica además el consultorio exacto. | Pertenecer a dos sedes no significa trabajar simultáneamente en ambas. La firma exigida de F5 no recibe consultorio y se conserva. |
| D11 | Factura vencida con abono | PAGADA si saldo cero; VENCIDA si sigue vencida; PARCIAL en los demás pagos. | Una obligación no deja de estar vencida por recibir un abono. Es una ampliación explícita de T4 respecto de la redacción simplificada del ejercicio. |
| D12 | Pagador y cartera | Abonos separados por PACIENTE o ASEGURADORA; Q19 mide solo la parte de aseguradora. | Permite conciliar copagos y cartera sin atribuir el pago del paciente a la aseguradora. Las facturas conservan ambas obligaciones históricas. |
| D13 | Sobrepagos y anuladas | Rechazar montos que excedan deuda por pagador, pagos a anuladas/pagadas y anulación con abonos. | No existe módulo de anticipos ni devoluciones. Admitir esos casos produciría saldos negativos o pagos sin obligación válida. |
| D14 | Consulta 8 de una tabla | Excepción pedagógica documentada: JOIN de tarifas, planes y servicios. | Identificar PARTICULAR por su código y mostrar el servicio requiere catálogos separados. Evita IDs fijos y desnormalización. Esta excepción se debe exponer al profesor. |
| D15 | Producción y anulaciones | Mes por fecha de atención; contar atenciones, excluir facturas anuladas del importe. | La prestación existió aunque la factura se anule. P5, Q27 y E5 usan el mismo criterio. El resumen es una fotografía regenerable; una anulación posterior requiere recalcular ese mes. |
| D16 | Cardinalidades clínicas | Máximo una atención por cita y una toma de signos por atención; varias fórmulas y órdenes, cada una con detalles. | Resuelve el alcance académico con relaciones explícitas. Una evolución intraconsulta con múltiples tomas sería una extensión que elimina UNIQUE(encounter_id) en vital_signs. |
| D17 | Validación de varias filas | Procedimientos, transacciones y bloqueo de filas padre; permisos impiden rutas alternativas operativas. | CHECK compara datos de una fila, no agendas ni afiliaciones completas. Bloquear médico/consultorio/paciente/factura evita la carrera de comprobar y luego insertar. |
| D18 | Datos históricos | Copiar precios, copago, aseguradora, duración, unidad y rango en sus movimientos. | Una modificación de catálogo no debe reescribir una factura, cambiar la duración de una cita ni alterar la interpretación de un resultado pasado. |
| D19 | Borrado y corrección | Facturas inmutables salvo estado/anulación controlados; movimientos clínicos sin UPDATE/DELETE operativo. | Con cinco triggers, permitir modificar libremente prescription_items permitiría eludir el control de alergias del INSERT. Se elige captura de nuevas operaciones y conservación del historial. |
| D20 | Naturaleza académica | Datos personales ficticios, tarifas y copagos didácticos; CUPS de fuentes oficiales de referencia. | El caso pide modelar el porcentaje por plan. No se afirma que esos porcentajes, precios o rangos simplificados correspondan a liquidación sanitaria real. |
| D21 | README referido a sección ausente | Incluir reglas corroboradas, normalización, decisiones, ejecución, seguridad y pruebas. | El texto recibido remite a una sección 12 que no aparece en el material suministrado. Se construye un README completo con los requisitos que sí están presentes. |

## Modelo de 44 tablas

| N | Tabla | Responsabilidad |
| --- | --- | --- |
| 1 | document_types | Catálogo de identificación; el número solo es único dentro de su tipo. |
| 2 | patients | Paciente; correo opcional, teléfonos en tabla independiente por 1FN. |
| 3 | patient_phones | UNIQUE sobre columna generada permite como máximo un teléfono principal sin sexto trigger. El alta exige uno. |
| 4 | emergency_contacts | Varios contactos de emergencia por paciente. |
| 5 | insurers | Aseguradoras; datos ficticios para evitar atribuir convenios reales. |
| 6 | plans | Cuatro planes cerrados; excepción justificada al mínimo de diez filas. |
| 7 | patient_affiliations | Historial por intervalos inclusivos sin solapamiento; is_active es mantenimiento, no borra cobertura histórica. |
| 8 | doctors | Profesionales identificados por registro médico único. |
| 9 | specialties | Especialidades independientes de las sedes. |
| 10 | doctor_specialties | Relación N:M médico-especialidad; descomposición en 4FN. |
| 11 | branches | Las cuatro sedes expresamente fijadas por el negocio. |
| 12 | consulting_rooms | El número de consultorio se repite entre sedes, no dentro de una sede. |
| 13 | doctor_branches | Relación N:M médico-sede, separada de especialidades. |
| 14 | doctor_schedules | Horario semanal: 0 lunes a 6 domingo; procedimientos verifican sede y solapamientos. |
| 15 | doctor_absences | Novedades por intervalo semiabierto [inicio,fin); cualquier intersección impide agendar. |
| 16 | appointment_types | Duración base del tipo; la cita conserva copia para no cambiar citas históricas. |
| 17 | cancellation_reasons | Lista controlada de motivos de cancelación. |
| 18 | users | Responsable de negocio; username se vincula con USER() de MySQL, nunca con CURRENT_USER() del definer. |
| 19 | appointments | Agenda: especialidad acreditada por FK compuesta; duración histórica y motivo obligatorio por CHECK. |
| 20 | appointment_status_history | Auditoría de cambios e inserción inicial explícita; nunca se modifica desde los roles operativos. |
| 21 | reminders | Un recordatorio por cita; el evento encola, un proveedor externo efectuaría el envío real. |
| 22 | satisfaction_surveys | Una encuesta por cita atendida; procedimiento valida el estado y fecha. |
| 23 | encounters | Una atención por cita; alta transaccional junto con diagnóstico principal y cambio a ATENDIDA. |
| 24 | vital_signs | Una toma por atención; CHECK también protege UPDATE. El trigger requerido mejora el mensaje del INSERT. |
| 25 | diagnoses | Catálogo CIE-10. |
| 26 | encounter_diagnoses | Sin diagnóstico repetido y máximo un principal; el procedimiento garantiza mínimo uno. |
| 27 | services | Un catálogo CUPS para consultas y procedimientos, sin duplicación de entidades. |
| 28 | encounter_services | Servicios realmente prestados; origen único de los renglones de la factura. |
| 29 | active_ingredients | Alergias por principio activo y no por marca comercial. |
| 30 | medications | Medicamento comercial; composición separada para admitir combinaciones. |
| 31 | medication_active_ingredients | Tabla adicional elegida para completar 44: N:M medicamento-principio activo. Se comprueban todos sus componentes. |
| 32 | patient_allergies | Antecedente alérgico por paciente y principio activo. |
| 33 | prescriptions | Una atención admite varias fórmulas, cada una con varios medicamentos. |
| 34 | prescription_items | Detalle inmutable para roles operativos; trigger impide alergia a cualquier componente. |
| 35 | lab_tests | Rangos simplificados por examen según alcance académico, sin estratificar por edad o sexo. |
| 36 | lab_orders | Encabezado de orden de laboratorio. |
| 37 | lab_order_items | Exámenes solicitados en la orden. |
| 38 | lab_results | Copia histórica de unidad y rango; alerta calculada, sin depender de cambios futuros del catálogo. |
| 39 | service_rates | Tarifas temporales por servicio y plan; evitar solapamiento requiere procedimiento con bloqueo. |
| 40 | invoices | Factura conserva plan, aseguradora, copago e importes del día de la atención; anulación sin refacturar. |
| 41 | invoice_items | Precio copiado, nunca leído de la tarifa actual para reconstruir el total histórico. |
| 42 | payment_methods | Medios diferenciados para conciliación de pagos. |
| 43 | payments | Abono con pagador y referencia única; procedimiento bloquea factura y evita sobrepago por pagador. |
| 44 | monthly_production_summary | Resumen persistido por médico y mes de atención; anuladas excluidas del importe, atenciones conservadas. |

## Normalización

1FN. Los teléfonos del paciente no se guardan en una celda como 300… / 310…. Cada número ocupa una fila de patient_phones; cada medicamento formulado ocupa una fila de prescription_items.

2FN. En una relación candidata (doctor_id, specialty_id), el nombre del médico depende solo de doctor_id y el nombre de especialidad solo de specialty_id. Ambos se almacenan en sus entidades. Aunque la convención exige id sustituto, el par permanece como clave candidata UNIQUE.

3FN. La cita guarda consulting_room_id; la sede del consultorio y su ciudad se obtienen mediante consulting_rooms y branches. No se repiten esos datos en cada cita. El nombre de aseguradora está en insurers y no en cada afiliación.

4FN. Si un médico tiene dos especialidades y dos sedes, una tabla de ternas tendría cuatro combinaciones para dos hechos independientes. doctor_specialties conserva dos filas y doctor_branches otras dos. Q11 reconstruye las cuatro combinaciones cuando se necesitan.

Las copias históricas de precio, rango, copago y duración son decisiones temporales deliberadas. La tarifa actual no determina el precio pactado en una factura antigua; por ello no representan una duplicación accidental que deba eliminarse.

## Cuadro de decisiones técnicas

| Archivo o área | Mecanismo elegido | Explicación para la sustentación |
| --- | --- | --- |
| 01_ddl.sql | PK sustituta BIGINT y claves naturales UNIQUE | Cumple la convención sin perder unicidad del negocio. Una tabla puente tiene id y UNIQUE del par relacionado. |
| 01_ddl.sql | CHECK y FK sin nombre | Protegen rangos, fechas y referencias incluso fuera de los procedimientos. No se agregan CHARACTER SET ni COLLATE al DDL. |
| 01_ddl.sql | UNIQUE sobre columna generada que devuelve NULL | Admite varias filas secundarias y solo una principal para teléfono o diagnóstico. El mínimo de uno se garantiza en el alta transaccional. |
| 02_dml.sql | INSERT con columnas, sin id y con fechas explícitas | La carga no depende de suponer secuencias numéricas. LAST_INSERT_ID enlaza los registros recién creados. |
| 02_dml.sql | Escenarios diseñados desde las treinta preguntas | Permite probar anti-joins, empates, pacientes alérgicos, cobertura histórica, tarifas cambiantes y cartera pendiente. |
| 03_dql.sql | Preagregación, EXISTS y rankings con desempate | Evita duplicar facturas al unir abonos y devuelve todos los empatados donde lo pide el ejercicio. ROW_NUMBER se justifica en Q30. |
| 04_funciones.sql | Cálculos puros separados de consultas a tablas | F1 y F2 son DETERMINISTIC NO SQL. F3–F5 son NOT DETERMINISTIC READS SQL DATA. Declararlo correctamente explica el comportamiento ante cambios de datos. |
| 05_procedimientos.sql | START TRANSACTION, COMMIT y EXIT HANDLER | Un error revierte toda la operación. RESIGNAL conserva la causa; no deja una factura sin detalles o una fórmula incompleta. |
| 05_procedimientos.sql | SELECT FOR UPDATE de recursos estables | Dos sesiones no pueden reservar el mismo médico a la vez ni abonar sobre el mismo saldo. El orden médico→consultorio reduce interbloqueos. |
| 05_procedimientos.sql | Tablas temporales de sesión | P4 materializa precios una vez y P5 construye el reporte con cursor. No aumentan las 44 tablas permanentes ni mezclan resultados entre usuarios. |
| 06_triggers.sql | Cinco automatismos y defensas locales | Cada trigger tiene una responsabilidad. Las reglas restantes se controlan por procedimientos y DCL; no se crean triggers adicionales. |
| 07_eventos.sql | AT + 2 segundos, corte fijo y deshabilitación | La evidencia es repetible sin esperar un día o un mes. CURRENT_TIMESTAMP sirve solo para programar la prueba, no para decidir la fecha clínica. |
| 08_dcl.sql | EXECUTE selectivo y vistas con definidor | Los roles pueden cumplir su función sin obtener permisos para saltarse validaciones o ver información de otro módulo. |
| Pruebas | Comprobación de código real de error | Un caso negativo aprueba solamente si falla por la causa prevista. Las cuentas separadas prueban los permisos efectivos, no permisos simulados. |

## Las cinco funciones

| Objeto | Construcción | Por qué se eligió |
| --- | --- | --- |
| F1 fn_edad | TIMESTAMPDIFF y validación de fecha | Edad cumplida, cumpleaños pendiente y rechazo de nacimiento posterior. |
| F2 fn_imc | Conversión cm a m y redondeo | NULL con talla nula/cero, rechazo de negativos; resultado a dos decimales. |
| F3 fn_tarifa_vigente | Filtro temporal y conteo de coincidencias | Error si faltan tarifas o si hay superposición; nunca seleccionar una arbitrariamente. |
| F4 fn_saldo_factura | Total menos SUM de abonos | Anulada vale cero; inexistente genera error y no se confunde con pagada. |
| F5 fn_medico_disponible | Horario, novedades y citas no canceladas | Intervalos semiabiertos permiten citas adyacentes. P3 añade consultorio y bloqueos. |

## Procedimientos obligatorios y anulación

| Objeto | Construcción | Por qué se eligió |
| --- | --- | --- |
| P1 sp_registrar_paciente | Paciente y teléfono juntos | Evita alta incompleta; UNIQUE protege documento incluso con concurrencia. |
| P2 sp_cancelar_cita | Estado y motivo validados bajo bloqueo | Impide cancelar una cita ya atendida o cancelada; T3 audita. |
| P3 sp_agendar_cita | Bloquea médico y consultorio antes de validar | Garantiza especialidad, sede, horario concreto, ausencia de novedad y de cruces. |
| P4 sp_facturar_atencion | Bloquea atención, paciente y plan | Factura una sola vez, usa afiliación y tarifa de la fecha de atención y conserva importes históricos. |
| P5 sp_reporte_produccion | Cursor por médico y tabla temporal | Incluye producción cero; promedio = valor no anulado / atenciones del período inclusivo. |
| DCL sp_anular_factura | Bloquea la factura y revisa abonos | No existe, ya anulada, motivo vacío o abonos son causas de rechazo. |

## Los cinco triggers

| Trigger | Responsabilidad | Decisión funcional y estructural |
| --- | --- | --- |
| T1 vital_signs BEFORE INSERT | Validación de signos con mensaje en español | El CHECK equivalente también protege UPDATE administrativo. No se acepta sistólica 1200 ni temperatura 5. |
| T2 invoices BEFORE DELETE | SIGNAL siempre | Nunca se borra una factura por DML. El rol operativo tampoco dispone de DELETE. |
| T3 appointments AFTER UPDATE | Auditoría solo si cambia el estado | Inserta en historial y valida transición; no modifica appointments dentro de su propio trigger. |
| T4 payments AFTER INSERT | Valida saldo y actualiza invoices | No actualiza payments. Rechaza sobrepago y conserva VENCIDA mientras haya deuda; evita error 1442. |
| T5 prescription_items BEFORE INSERT | Cruce entre todos los componentes y alergias | Una alergia al segundo ingrediente también rechaza la fórmula. Las recetas no son editables por los roles operativos. |

## Los cinco eventos

| Evento | Operación | Decisión funcional y estructural |
| --- | --- | --- |
| E1 evt_marcar_inasistencias_diario | Actualizar citas pendientes anteriores al cierre | T3 escribe historial con responsable SISTEMA. |
| E2 evt_generar_recordatorios_diario | Crear pendientes para citas activas de mañana | UNIQUE de cita evita duplicación; no realiza un envío externo. |
| E3 evt_vencer_afiliaciones_diario | Inactivar afiliaciones terminadas antes del corte | La fecha sigue definiendo cobertura histórica, no is_active. |
| E4 evt_marcar_facturas_vencidas_diario | Marcar vencidas las pendientes con más de treinta días | No afecta pagadas ni anuladas; saldo lo mantiene la ruta de pagos. |
| E5 evt_resumen_produccion_mensual | Guardar atenciones e importe no anulado de noviembre | UNIQUE médico/mes y UPSERT hacen repetible el cálculo. |

## Permisos por rol

| Rol | Puede consultar | Puede operar | Restricciones |
| --- | --- | --- | --- |
| Recepción | Pacientes, catálogos administrativos y agenda | Altas, agenda, confirmación, cancelación y encuesta mediante procedimientos | Sin datos clínicos, facturas ni UPDATE directo de citas. |
| Médico | Pacientes, catálogos clínicos y vistas de sus atenciones | Atención, signos, diagnósticos, servicios, alergias, fórmulas y laboratorio por procedimientos | Sin facturación, sin DELETE clínico y sin agenda de otros médicos. |
| Facturación | Atenciones sin notas clínicas, tarifas y finanzas | Facturar, abonar, anular y obtener producción mediante procedimientos | Sin diagnósticos, fórmulas o laboratorio; sin UPDATE de facturas. |
| Auditor | Lectura de negocio con exclusiones de datos personales | Ninguna escritura | Sin documento, dirección, ciudad, correo, teléfonos ni contactos de pacientes. |
| Admin BD | Todo dentro de medicita_ips | Administración del esquema y sus objetos | Sin SELECT sobre mysql.user ni privilegios globales otorgados por este proyecto. |

## Reglas entre varias filas y concurrencia

| Regla | Objeto que la resuelve | Defensa adicional |
| --- | --- | --- |
| Un principal por paciente | P1 crea paciente y teléfono juntos | UNIQUE de primary_patient_id impide dos principales. |
| Afiliaciones no superpuestas | sp_registrar_afiliacion bloquea patients | P4 de facturación comprueba cobertura única antes de emitir. |
| Agenda sin cruces | P3 bloquea doctors y consulting_rooms | F5 verifica intervalos y P3 comprueba el lugar exacto. |
| Novedad sin citas existentes | sp_registrar_novedad bloquea doctors | Rechaza antes de crear una indisponibilidad incompatible. |
| Un principal por atención | sp_registrar_atencion crea principal en transacción | UNIQUE del principal y del par atención/diagnóstico. |
| Recetas seguras | sp_registrar_formula y T5 bloquean patients | Sin UPDATE ni DELETE operativo sobre fórmulas. |
| Tarifas no superpuestas | sp_registrar_tarifa bloquea plans | F3 rechaza cero o varias coincidencias. |
| Factura consistente | P4 materializa renglones y total | UNIQUE de atención y captura de errores con ROLLBACK. |
| Pagos y anulación excluyentes | sp_registrar_abono y sp_anular_factura bloquean invoices | T4 rechaza exceso y actualiza estado. |
| Encuesta solo tras atención | sp_registrar_encuesta | UNIQUE y CHECK de 1 a 5. |

## Objetos de apoyo y límites de privilegios

Los apoyos hacen efectiva la decisión de conceder EXECUTE en lugar de INSERT, UPDATE y DELETE. No se pueden sustituir por permisos de escritura directa sin perder validaciones entre filas. Las rutinas privadas sp_assert_actor y sp_assert_doctor no se conceden a roles operativos.

sp_confirmar_cita controla la transición pendiente. sp_registrar_atencion crea atención, diagnóstico principal y servicio juntos. sp_registrar_signos, sp_agregar_diagnostico y sp_agregar_servicio controlan el registro clínico y congelan servicios después de facturar.

sp_registrar_formula y sp_ordenar_laboratorio reciben arreglos JSON como transporte y los descomponen en tablas normalizadas. sp_registrar_resultado copia el rango de referencia. sp_registrar_alergia comparte el bloqueo de paciente con formular. sp_registrar_encuesta valida que la cita haya sido atendida.

sp_registrar_abono valida pagador, saldo, fecha y referencia con bloqueo de factura. sp_registrar_afiliacion, sp_registrar_tarifa, sp_registrar_novedad y sp_registrar_horario son entradas de mantenimiento administrativo que comprueban solapamientos.

Cada procedimiento que inicia una transacción constituye una operación completa. Debe invocarse fuera de una transacción externa; MySQL no ofrece transacciones anidadas. El llamador puede reintentar un error de interbloqueo; no debe saltarse las validaciones.

Las transacciones operativas usan READ COMMITTED junto con SELECT FOR UPDATE. Así, tras esperar un bloqueo, una nueva lectura observa los cambios ya confirmados; el bloqueo de la fila padre sigue serializando la reserva, la tarifa o el saldo relevante.

Hay **23 procedimientos funcionales**: cinco principales y 17 apoyos en 05, más sp_anular_factura en 08. Los auxiliares sp_test_expect y sp_test_assert se eliminan después de cada bloque de pruebas. Hay 11 vistas y exactamente 44 tablas base; las dos tablas TEMPORARY son de sesión y se eliminan al terminar.

Los roles operativos no reciben INSERT, UPDATE o DELETE directos sobre movimientos. Para laboratorio, fórmulas y atención se utilizan procedimientos que verifican propiedad y consistencia. El administrador es una cuenta de confianza: no se pretende impedirle alterar el DDL o saltarse las rutas recomendadas.

El corte de reportes es el cierre del 30 de noviembre de 2026. Citas e indisponibilidades usan [inicio, fin); tarifas y afiliaciones usan fechas inclusivas. is_active es mantenimiento, no una regla para reconstruir cobertura histórica.

Las pruebas de 05 se realizan antes de instalar los triggers; sus filas temporales se limpian allí. La carga de 02 registra el historial inicial explícitamente. Desde 06, el trigger registra los cambios posteriores. Las comprobaciones finales verifican que cada estado de cita esté respaldado por su historial.

## Producción y eventos

El mes corresponde a la fecha de atención. Se cuentan atenciones aunque su factura esté anulada, pero no se suma el importe anulado. monthly_production_summary es una fotografía regenerable mediante el cuerpo de E5. Si después se anula una factura de un mes cerrado, se debe regenerar ese mes; esta entrega lo hace después de la prueba de anulación.

E2 crea pendientes, no envía mensajes a personas reales. Las pruebas de eventos se programan a dos segundos y se comprueban tras cuatro segundos. Al terminar se deshabilitan y se restaura event_scheduler. Para operación permanente, cambiar a calendarios diarios/mensuales y reemplazar el corte fijo por la política operativa correspondiente.

## Diagramas del enunciado

El diagrama ER debe dibujarse a mano y fotografiarse. El lógico se debe obtener por ingeniería inversa del DDL en Workbench o DBeaver. No se incluyen imágenes que pretendan sustituir esas evidencias.

## Fuentes

- Enunciado MediCita IPS: Entrevistas 1–3 y secciones 3–10 suministradas por el estudiante.
- [MySQL Stored Object Access Control](https://dev.mysql.com/doc/refman/8.4/en/stored-objects-security.html)
- [MySQL Restrictions on Stored Programs](https://dev.mysql.com/doc/refman/8.4/en/stored-program-restrictions.html)
- [MySQL Information Functions](https://dev.mysql.com/doc/refman/8.4/en/information-functions.html)
- [CUPS de referencia de Minsalud](https://minsalud.gov.co/sites/rid/Lists/BibliotecaDigital/RIDE/VP/DOA/condiciones-salud-upc-incentivos-calidad-resultados-salud-2022.pdf)
- [Consulta especializada de referencia](https://www.minsalud.gov.co/Normatividad_Nuevo/Acuerdo%20030%20de%202011%20-%20Documento%20Tecnico%20UPC%202012.pdf)

Los códigos de servicios se tomaron como referencias académicas de documentación de Minsalud, no como una certificación de vigencia integral del catálogo CUPS en 2026. Tarifas, copagos, nombres y contactos son datos ficticios; los rangos de laboratorio siguen el alcance simplificado de las entrevistas.

La opción --commands está documentada en el [manual del cliente MySQL 26.10](https://dev.mysql.com/doc/refman/26.10/en/mysql-command-options.html).


## Programa de crónicos

El módulo permite seguir a pacientes con hipertensión y diabetes que abandonan sus controles o presentan mediciones fuera de meta. Reutiliza pacientes, médicos, atenciones, diagnósticos y teléfonos; añade inscripciones, controles y alertas para enfermería.

### Ejecución y archivos

Se conserva la ubicación de los scripts del repositorio recibido: están en su raíz. Ejecutar 01 a 08 en orden y después **09_examen_cronicos.sql**, completo, como administrador de la base. El 09 contiene las cinco secciones exigidas: DDL, DML, DQL, DQL avanzado y DCL. La fecha de corte es el cierre del **30 de noviembre de 2026**. No depende de la fecha del computador.

En el cliente mysql, después de completar los ocho scripts:

~~~sql
SOURCE D:/Campusland/MediCita IPS/09_examen_cronicos.sql;
~~~

En DBeaver abrir el archivo y usar **Ejecutar script SQL** (Alt+X); no ejecutar solo la sentencia donde está el cursor ni una selección incompleta. Los delimitadores pertenecen al procesamiento del script. El instalador necesita privilegios de creación de rutinas, triggers, eventos, roles y usuarios, además de activar event_scheduler para las pruebas. Estas duran unos ocho segundos por las dos ejecuciones del evento.

El mensaje final es **EXAMEN_CRONICOS_OK**, con 10 metas, 14 inscripciones, 31 controles, 36 mediciones y 16 alertas. ERROR_ESPERADO_OK indica una prueba negativa que terminó con el código y la causa correctos. Los auxiliares de prueba se eliminan al finalizar.

El 09 empieza reconstruyendo solamente las cinco tablas del módulo, como pide el examen: volverlo a ejecutar elimina los datos previos de ese módulo. No usarlo como actualización de una instalación con datos reales. La búsqueda activa usa NOT EXISTS para no duplicar diagnósticos secundarios.

### Compatibilidad y excepciones expresas

- **Paciente activo:** RC-02 y el procedimiento exigen este estado, pero el esquema original no lo tenía y la sección DML limita los cambios a tablas existentes. Se autorizó agregar **patients.is_active** desde el 09, con valor inicial TRUE, NOT NULL y CHECK booleano. Es una excepción documentada a esa limitación; no se cambia 01_ddl.sql ni se confunde paciente activo con afiliación vigente. Las pruebas de paciente y médico inactivos restauran sus estados originales.
- **DML base:** por solicitud expresa se corrigió 02_dml.sql. La prueba 1062 ahora intenta repetir realmente el documento del paciente, en vez del código del catálogo document_types. Antes del COMMIT se verifican las cantidades esperadas y un diagnóstico principal por atención. Se conservó la carga transaccional existente y sus protecciones frente a una base ya cargada. Los otros siete scripts base permanecen intactos.
- **Diagnóstico confirmado:** en el modelo recibido, estar registrado en encounter_diagnoses de una atención representa la confirmación. No existe una clasificación de sospecha/confirmación. También cuentan los diagnósticos secundarios. Se considera toda la fecha de inscripción, no solo las 00:00.
- **Historial:** una inscripción egresada impide reinscribir en el mismo programa. Enfermería no recibe DELETE. Un administrador de confianza conserva sus facultades de mantenimiento.
- **Metas y alertas:** no se persiste una columna fuera_de_meta. La alerta conserva en su detalle el valor y los límites usados cuando se produjo; no reescribe el pasado si el comité cambia metas después.
- **Gestión:** se exige fecha y nota no vacía al gestionar una alerta, conforme a la entrevista. Las alertas abiertas no contienen datos de gestión.
- **Controles y atenciones:** el enlace a una atención es opcional y exclusivo; si se usa, corresponde a un control de MEDICINA del mismo paciente. Una atención no se reutiliza para los dos programas.
- **Fechas:** las consultas y la función excluyen controles realizados después de la fecha de referencia. Los controles programados el día del corte cuentan como debidos en la consulta 3; el evento solo marca incumplidos los de fecha anterior al corte. El atraso exige estrictamente más días que el intervalo.
- **Bonificación:** se combinan las mediciones de controles de cualquier programa del paciente hipertenso y los signos vitales de consultas. Ante empate exacto de fecha y hora se prioriza CONSULTA y luego el mayor identificador de su fuente. Sin ninguna toma, el paciente no tiene una última presión y se excluye; no se inventa un valor ni un estado.

### Tablas y relaciones

| Tabla nueva | Contenido y referencias |
| --- | --- |
| program_goals | Diez metas exactas: cuatro de HIPERTENSION y seis de DIABETES. UNIQUE(program,indicator). Los programas e indicadores son ENUM, sin agregar tablas de catálogo. |
| program_enrollments | Paciente, programa, médico, fecha de inscripción, intervalo y egreso. FK a patients y doctors. UNIQUE(patient_id,program). |
| program_controls | Fecha programada, tipo, estado, realización y nota. FK a program_enrollments y FK opcional a encounters. Una atención por control y un control por inscripción y fecha. |
| control_measurements | Indicador y valor positivo. FK a program_controls; UNIQUE(control_id,indicator). |
| program_alerts | Tipo, detalle, fecha, estado y gestión. FK a program_enrollments y FK opcional a control_measurements. Una alerta por medición y una SIN_CONTROL abierta por inscripción. |

La relación entre metas e inscripciones se obtiene por programa. Una medición sin meta permitida en ese programa no debe ser rechazada por una FK a program_goals. Los pacientes y atenciones no se duplican.

### Reglas y mecanismos de protección

| Reglas | Mecanismo |
| --- | --- |
| RC-01: dos programas | ENUM y validación con mensaje en sp_inscribir_paciente_cronico. |
| RC-02: paciente activo y diagnóstico previo | Procedimiento: consulta patients.is_active, encounters, appointments, encounter_diagnoses y diagnoses. |
| RC-03: inscripción única | UNIQUE(patient_id,program), bloqueo de paciente y validación del procedimiento. |
| RC-04: médico activo e intervalo | FK a doctors; procedimiento para su estado; CHECK del intervalo 30/60/90. |
| RC-05: egreso consistente | CHECK de estado, fecha y motivo no vacío; fecha no anterior a inscripción. |
| RC-06: metas únicas y límites | UNIQUE(program,indicator) y CHECK de al menos un límite y máximo mayor al mínimo cuando existen ambos. |
| RC-07: realización si y solo si REALIZADO | CHECK entre estado y nulabilidad de performed_at. |
| RC-08: unicidad de atención y día | UNIQUE(encounter_id), UNIQUE(enrollment_id,scheduled_on). Triggers de apoyo verifican el paciente del enlace. |
| RC-09: indicador único y valor positivo | UNIQUE, CHECK y trg_control_measurements_after_insert. |
| RC-10: alerta inmediata | trg_control_measurements_after_insert inserta en program_alerts; un fallo revierte también la medición por InnoDB. |
| RC-11: atrasos e incumplidos | evt_alertar_sin_control_diario y fn_dias_sin_control; NOT EXISTS y columna generada UNIQUE para SIN_CONTROL abierta. |
| RC-12: tipo, medición y gestión | CHECK de presencia de measurement_id, managed_at y management_note; FK y permisos limitados. |

Además del trigger exigido se agregan dos defensas sobre program_controls: BEFORE INSERT verifica cronología y pertenencia de la atención; BEFORE UPDATE evita que un control con mediciones pierda su realización o cambie de inscripción/atención. Esto impide que el permiso legítimo de actualizar estados deje mediciones en controles no realizados. No se agregan tablas adicionales.

### Función, procedimiento y evento

**fn_dias_sin_control** se declara **NOT DETERMINISTIC READS SQL DATA**: consulta tablas y el mismo par de argumentos puede devolver otro resultado después de registrar un control. Devuelve NULL para una inscripción inexistente o fecha NULL; ignora realizaciones posteriores a la referencia. Si la fecha precede a la inscripción, devuelve la diferencia negativa, sin convertirla artificialmente en cero.

**sp_inscribir_paciente_cronico** valida programa, intervalo, fecha, existencia y actividad del paciente/médico, diagnóstico a la fecha e inscripción previa. Bloquea al paciente para serializar intentos concurrentes. La inscripción y el primer control de enfermería se guardan en una transacción con ROLLBACK y RESIGNAL ante error. Se invoca como operación completa, fuera de otra transacción del llamador.

**evt_alertar_sin_control_diario** conserva el corte fijo dentro del cuerpo. CURRENT_TIMESTAMP solo programa su ejecución de prueba. Se ejecuta a los dos segundos, se espera con SLEEP(4), se comprueba el resultado y se repite. Al final queda DISABLED y se restaura el valor previo del planificador. No envía mensajes ni efectúa llamadas reales.

### Rol de enfermería

Rol: **rol_enfermeria_cronicos**. Usuario de prueba: **enfermera_medicita@localhost**. Contraseña exclusivamente académica: **Cronicos_Practica_2026!**.

Puede leer las cinco tablas, nombres de pacientes y médicos y teléfonos; programar controles; actualizar únicamente estado, realización y nota; insertar mediciones; gestionar únicamente estado, fecha y nota de alertas; ejecutar el procedimiento de inscripción y la función.

No puede leer documento, dirección ni correo; consultar facturas o diagnósticos; cambiar metas; modificar mediciones; insertar inscripciones directamente; reasignar controles; alterar detalles de alertas ni borrar registros. Los permisos se limitan por tabla y columna, sin SELECT ni escritura generales sobre medicita_ips.*. El SQL incluye SHOW GRANTS con el rol, evidencia de conexiones independientes y limpieza opcional comentada.

### Validación realizada

- MySQL Server 26.10.0 real en una instancia temporal separada del servidor habitual; nueve scripts ejecutados completos.
- 49 tablas base: 44 originales y cinco nuevas; 11 vistas del proyecto base.
- Las seis consultas devuelven datos. Tras las pruebas: 12, 13, 10, 15, 3 y 12 filas respectivamente. Los conteos de algunas consultas cambian durante las pruebas porque se inscribe P17 y se realiza un control adicional.
- 19 comprobaciones de permisos y transacción con conexiones independientes. Se obtuvieron los errores reales 1142, 1143, 1370 y los SIGNAL de negocio esperados.
- Una prueba inyecta un fallo al crear el primer control: verifica que no quede la inscripción y retira el trigger temporal de prueba. Este trigger no forma parte de la instalación final.
- Cero mediciones en controles no realizados, cero alertas faltantes para mediciones fuera de meta, cero inscripciones sin diagnóstico previo, cero enlaces a atenciones de otro paciente y cero alertas SIN_CONTROL abiertas duplicadas.
- La segunda ejecución del evento conserva el número de alertas. El evento queda deshabilitado.

Evidencia reproducible: [salida completa del examen](verificacion/09_examen_cronicos.out.txt), [permisos reales](verificacion/permisos_cronicos.txt), [integridad y resultados](verificacion/integridad_cronicos.json) y los seis archivos consulta_cronicos_N.tsv. Las pruebas no usan la base original del usuario.

### Diagramas y capturas

[Modelo completo en PNG](diagramas/00_diagrama_logico.png) · [versión vectorial del modelo](diagramas/00_diagrama_logico.svg) · [detalle del programa](diagramas/01_programa_cronicos.png).

El modelo vectorial se obtiene por ingeniería inversa de INFORMATION_SCHEMA después de ejecutar los nueve scripts. Se conserva el inventario exacto en verificacion/esquema_real.json y la fuente Graphviz DOT. No es un dibujo inferido antes de crear las tablas. La vista detallada muestra las cinco tablas nuevas y su integración clínica.

Capturas reales de DBeaver consultando la instancia de validación:

![Trigger de mediciones y alertas](evidencias/01_trigger.png)

![Evento de atraso, alertas únicas y estado deshabilitado](evidencias/02_evento.png)

### Referencias de implementación

- [MySQL: comportamiento y reversión de triggers](https://dev.mysql.com/doc/refman/8.0/en/trigger-syntax.html).
- [MySQL: permisos por columnas mediante GRANT](https://dev.mysql.com/doc/refman/8.0/en/grant.html).
