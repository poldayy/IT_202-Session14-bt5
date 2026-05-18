USE RikkeiClinicDB;

-- =========================================================
-- EMERGENCY HOSPITALIZATION AUTOMATION
-- =========================================================
-- BUSINESS FLOW:
-- 1. Create Appointment
-- 2. Assign Empty Bed
--
-- REQUIREMENTS:
-- - Must use TRANSACTION
-- - Must separate logic into:
--      + Master Procedure
--      + Child Procedure
-- - If any step fails -> rollback entire process
--
-- ERROR CASES:
-- 1. No empty bed
-- 2. Patient already hospitalized
-- 3. Department does not exist
-- =========================================================



-- =========================================================
-- PART A - SYSTEM DESIGN
-- =========================================================

-- FLOWCHART (TEXT VERSION)
--
-- START
--   |
-- START TRANSACTION
--   |
-- [CHECK] Department exists?
--   |----NO----> ROLLBACK + ERROR
--   |
-- [CHECK] Patient already has bed?
--   |----YES---> ROLLBACK + ERROR
--   |
-- CALL FindAvailableBed()
--   |
-- [CHECK] Found empty bed?
--   |----NO----> ROLLBACK + ERROR
--   |
-- INSERT Appointment
--   |
-- UPDATE Bed Assign
--   |
-- COMMIT
--   |
-- SUCCESS
--
--
-- COMMUNICATION DESIGN:
-- Master Procedure receives:
--   IN  -> patient, doctor, datetime, department
--   OUT -> message
--
-- Child Procedure:
--   IN  -> department_id
--   OUT -> available_bed_id
--
-- OUT parameter is used to "return" empty bed ID
-- from child procedure back to master procedure.
-- =========================================================



-- =========================================================
-- CLEAN OLD PROCEDURES
-- =========================================================
DROP PROCEDURE IF EXISTS FindAvailableBed;
DROP PROCEDURE IF EXISTS EmergencyHospitalization;



-- =========================================================
-- CHILD PROCEDURE:
-- FIND AVAILABLE BED
-- =========================================================
DELIMITER //

CREATE PROCEDURE FindAvailableBed(
    IN p_department_id INT,
    OUT p_bed_id INT
)
BEGIN

    -- Find first empty bed in department
    SELECT bed_id
    INTO p_bed_id
    FROM Beds
    WHERE dept_id = p_department_id
      AND patient_id IS NULL
    LIMIT 1;

END //

DELIMITER ;



-- =========================================================
-- MASTER PROCEDURE:
-- HANDLE FULL HOSPITALIZATION FLOW
-- =========================================================
DELIMITER //

CREATE PROCEDURE EmergencyHospitalization(
    IN p_patient_id INT,
    IN p_doctor_id INT,
    IN p_appointment_time DATETIME,
    IN p_department_id INT,
    OUT p_message VARCHAR(255)
)
BEGIN

    -- =========================================
    -- LOCAL VARIABLES
    -- =========================================
    DECLARE v_bed_id INT;
    DECLARE v_department_count INT;
    DECLARE v_patient_bed_count INT;
    DECLARE v_new_appointment_id INT;

    -- =========================================
    -- SQL ERROR HANDLER
    -- =========================================
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;

        SET p_message = 'System Error';
    END;

    -- =========================================
    -- START TRANSACTION
    -- =========================================
    START TRANSACTION;

    -- =========================================
    -- CHECK:
    -- DEPARTMENT EXISTS?
    -- =========================================
    SELECT COUNT(*)
    INTO v_department_count
    FROM Departments
    WHERE dept_id = p_department_id;

    IF v_department_count = 0 THEN

        ROLLBACK;

        SET p_message = 'Rejected: Department does not exist';

    ELSE

        -- =====================================
        -- CHECK:
        -- PATIENT ALREADY HOSPITALIZED?
        -- =====================================
        SELECT COUNT(*)
        INTO v_patient_bed_count
        FROM Beds
        WHERE patient_id = p_patient_id;

        IF v_patient_bed_count > 0 THEN

            ROLLBACK;

            SET p_message = 'Rejected: Patient is already hospitalized';

        ELSE

            -- =================================
            -- CALL CHILD PROCEDURE
            -- FIND EMPTY BED
            -- =================================
            CALL FindAvailableBed(
                p_department_id,
                v_bed_id
            );

            -- ================================
            -- CHECK:
            -- NO EMPTY BED?
            -- ================================
            IF v_bed_id IS NULL THEN

                ROLLBACK;

                SET p_message = 'Rejected: No empty bed available';

            ELSE

                -- ============================
                -- GENERATE APPOINTMENT ID
                -- ============================
                SELECT IFNULL(MAX(appointment_id), 0) + 1
                INTO v_new_appointment_id
                FROM Appointments;

                -- ============================
                -- CREATE APPOINTMENT
                -- ============================
                INSERT INTO Appointments(
                    appointment_id,
                    patient_id,
                    doctor_id,
                    appointment_date,
                    status
                )
                VALUES(
                    v_new_appointment_id,
                    p_patient_id,
                    p_doctor_id,
                    p_appointment_time,
                    'Pending'
                );

                -- ============================
                -- ASSIGN BED
                -- ============================
                UPDATE Beds
                SET patient_id = p_patient_id
                WHERE bed_id = v_bed_id;

                -- ============================
                -- CONFIRM TRANSACTION
                -- ============================
                COMMIT;

                SET p_message =
                CONCAT(
                    'Hospitalization Successful - Bed ID: ',
                    v_bed_id
                );

            END IF;

        END IF;

    END IF;

END //

DELIMITER ;



-- =========================================================
-- TEST CASE 1:
-- SUCCESSFUL HOSPITALIZATION
-- Patient 3 currently has no bed
-- Department 2 has empty bed 201
-- =========================================================
CALL EmergencyHospitalization(
    3,
    101,
    '2026-06-15 09:00:00',
    2,
    @msg
);

SELECT @msg;



-- =========================================================
-- TEST CASE 2:
-- NO EMPTY BED
-- Department 3 has no empty bed
-- =========================================================
CALL EmergencyHospitalization(
    3,
    101,
    '2026-06-15 10:00:00',
    3,
    @msg
);

SELECT @msg;



-- =========================================================
-- TEST CASE 3:
-- PATIENT ALREADY HOSPITALIZED
-- Patient 1 already has bed 101
-- =========================================================
CALL EmergencyHospitalization(
    1,
    102,
    '2026-06-15 11:00:00',
    2,
    @msg
);

SELECT @msg;



-- =========================================================
-- TEST CASE 4:
-- DEPARTMENT DOES NOT EXIST
-- =========================================================
CALL EmergencyHospitalization(
    3,
    101,
    '2026-06-15 12:00:00',
    999,
    @msg
);

SELECT @msg;



-- =========================================================
-- VERIFY FINAL DATA
-- =========================================================

-- Check beds
SELECT *
FROM Beds;

-- Check appointments
SELECT *
FROM Appointments;