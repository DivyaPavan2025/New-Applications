/*CREATE DB and Tables*/
/* ============================================================================
   AUSTRALIAN MINING CMMS DATABASE ARCHITECTURE (MS-SQL SERVER / T-SQL)
   Role: Data Custodian - Mining Maintenance Systems (WA Operations)
   Modules: 
     1. Asset Registry
     2. Inventory & Procurement
     3. Preventive & Predictive Maintenance (PM/PdM)
     4. Work Order Management
     5. Resource & Cost
============================================================================ */

USE master;
GO

-- Drop database if it already exists for a clean build
IF EXISTS (SELECT name FROM sys.databases WHERE name = N'AustralianMiningCMMS')
BEGIN
    ALTER DATABASE AustralianMiningCMMS SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE AustralianMiningCMMS;
END
GO

CREATE DATABASE AustralianMiningCMMS;
GO

USE AustralianMiningCMMS;
GO

/* ============================================================================
   1. CREATE TABLES & RELATIONAL CONSTRAINTS
============================================================================ */

-- MODULE 1: ASSET REGISTRY
CREATE TABLE dbo.AssetRegistry (
    AssetID             VARCHAR(20)   NOT NULL PRIMARY KEY,
    ParentAssetID       VARCHAR(20)   NULL,
    FunctionalLocation  VARCHAR(50)   NOT NULL UNIQUE,
    AssetName           NVARCHAR(100) NOT NULL,
    AssetClass          VARCHAR(50)   NOT NULL,
    Manufacturer        VARCHAR(50)   NULL,
    Model               VARCHAR(50)   NULL,
    SerialNumber        VARCHAR(50)   NOT NULL UNIQUE,
    DEMIRS_PlantRegNo   VARCHAR(30)   NULL, -- WA Statutory Plant Registration
    Criticality         VARCHAR(20)   NOT NULL CHECK (Criticality IN ('A - Critical', 'B - High', 'C - Standard')),
    OperationalStatus   VARCHAR(25)   NOT NULL CHECK (OperationalStatus IN ('Operating', 'Standby', 'Down - Maintenance')),
    InstallDate         DATE          NOT NULL,
    CurrentEngineHours  INT           NOT NULL DEFAULT 0,
    CONSTRAINT FK_Asset_Parent FOREIGN KEY (ParentAssetID) REFERENCES dbo.AssetRegistry(AssetID)
);
GO

-- MODULE 2: INVENTORY & PROCUREMENT
CREATE TABLE dbo.InventoryProcurement (
    PartID              VARCHAR(20)    NOT NULL PRIMARY KEY,
    PartNumber          VARCHAR(50)    NOT NULL UNIQUE,
    PartDescription     NVARCHAR(150)  NOT NULL,
    Category            VARCHAR(50)    NOT NULL,
    WarehouseBin        VARCHAR(30)    NOT NULL,
    StockOnHand         INT            NOT NULL CHECK (StockOnHand >= 0),
    ReorderPoint        INT            NOT NULL CHECK (ReorderPoint >= 0),
    UnitCostAUD         DECIMAL(12, 2) NOT NULL CHECK (UnitCostAUD >= 0),
    LeadTimeDays        INT            NOT NULL,
    PreferredVendor     NVARCHAR(100)  NOT NULL,
    LastPurchaseOrder   VARCHAR(30)    NULL
);
GO

-- MODULE 3: PREVENTIVE & PREDICTIVE MAINTENANCE (PM / PdM)
CREATE TABLE dbo.PreventivePredictiveMaintenance (
    PMID                  VARCHAR(20)   NOT NULL PRIMARY KEY,
    AssetID               VARCHAR(20)   NOT NULL,
    MaintenanceStrategy   VARCHAR(30)   NOT NULL CHECK (MaintenanceStrategy IN ('Preventive (Time/Meter)', 'Predictive (Condition)')),
    TaskDescription       NVARCHAR(200) NOT NULL,
    FrequencyType         VARCHAR(25)   NOT NULL,
    IntervalValue         INT           NOT NULL,
    LastCompletedDate     DATE          NULL,
    NextDueDate           DATE          NOT NULL,
    ConditionMetric       VARCHAR(50)   NULL,
    ThresholdAlert        VARCHAR(50)   NULL,
    IsStatutory           BIT           NOT NULL DEFAULT 0, -- 1 = Statutory WA WHS Mines Regs
    CONSTRAINT FK_PM_Asset FOREIGN KEY (AssetID) REFERENCES dbo.AssetRegistry(AssetID)
);
GO

-- MODULE 4: WORK ORDER MANAGEMENT
CREATE TABLE dbo.WorkOrderManagement (
    WorkOrderID         VARCHAR(20)   NOT NULL PRIMARY KEY,
    AssetID             VARCHAR(20)   NOT NULL,
    PMID                VARCHAR(20)   NULL,     -- Nullable (Breakdowns/Corrective have no PM)
    PrimaryPartID       VARCHAR(20)   NULL,     -- Links to Inventory & Procurement
    WOType              VARCHAR(25)   NOT NULL CHECK (WOType IN ('PM01 - Preventive', 'CM02 - Corrective', 'BD03 - Breakdown', 'PD04 - Predictive')),
    Priority            VARCHAR(20)   NOT NULL CHECK (Priority IN ('1 - Emergency', '2 - Urgent', '3 - Routine', '4 - Shutdown')),
    WOStatus            VARCHAR(25)   NOT NULL CHECK (WOStatus IN ('Completed', 'In Progress', 'Scheduled', 'Awaiting Parts')),
    WorkDescription     NVARCHAR(250) NOT NULL,
    ISO_FailureCode     VARCHAR(50)   NULL,     -- Standardized ISO 14224 Failure Mode
    CreatedDate         DATE          NOT NULL,
    CompletedDate       DATE          NULL,
    DowntimeHours       DECIMAL(6, 2) NOT NULL DEFAULT 0.00,
    PartsQtyRequired    INT           NOT NULL DEFAULT 0,
    CONSTRAINT FK_WO_Asset FOREIGN KEY (AssetID) REFERENCES dbo.AssetRegistry(AssetID),
    CONSTRAINT FK_WO_PM    FOREIGN KEY (PMID) REFERENCES dbo.PreventivePredictiveMaintenance(PMID),
    CONSTRAINT FK_WO_Part  FOREIGN KEY (PrimaryPartID) REFERENCES dbo.InventoryProcurement(PartID)
);
GO

-- MODULE 5: RESOURCE & COST
CREATE TABLE dbo.ResourceAndCost (
    CostEntryID         VARCHAR(20)    NOT NULL PRIMARY KEY,
    WorkOrderID         VARCHAR(20)    NOT NULL,
    PartID              VARCHAR(20)    NULL,
    TechnicianID        VARCHAR(20)    NOT NULL,
    TradeRole           VARCHAR(60)    NOT NULL,
    CrewRoster          VARCHAR(30)    NOT NULL,
    LaborHours          DECIMAL(6, 2)  NOT NULL,
    HourlyRateAUD       DECIMAL(8, 2)  NOT NULL,
    LaborCostAUD        AS (CAST(LaborHours * HourlyRateAUD AS DECIMAL(12, 2))) PERSISTED,
    PartQtyUsed         INT            NOT NULL DEFAULT 0,
    MaterialCostAUD     DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    TotalCostAUD        AS (CAST((LaborHours * HourlyRateAUD) + MaterialCostAUD AS DECIMAL(12, 2))) PERSISTED,
    CostCenter          VARCHAR(30)    NOT NULL,
    PostingDate         DATE           NOT NULL,
    CONSTRAINT FK_Cost_WO   FOREIGN KEY (WorkOrderID) REFERENCES dbo.WorkOrderManagement(WorkOrderID),
    CONSTRAINT FK_Cost_Part FOREIGN KEY (PartID) REFERENCES dbo.InventoryProcurement(PartID)
);
GO

/* ============================================================================
   2. POPULATE REALISTIC AUSTRALIAN MINING DATA
============================================================================ */

-- 2.1 POPULATE ASSET REGISTRY (Pilbara Iron Ore Site Hierarchy)
INSERT INTO dbo.AssetRegistry 
    (AssetID, ParentAssetID, FunctionalLocation, AssetName, AssetClass, Manufacturer, Model, SerialNumber, DEMIRS_PlantRegNo, Criticality, OperationalStatus, InstallDate, CurrentEngineHours)
VALUES
    ('AST-1000', NULL,       'WA-PIL-MINE01',          'Pilbara Iron Ore Operations',   'Mine Site',        'N/A',          'Site-01',         'SN-SITE-001',   NULL,         'A - Critical', 'Operating',          '2015-03-12', 85000),
    ('AST-1100', 'AST-1000', 'WA-PIL-MINE01-HME',      'Heavy Mobile Equipment Fleet',  'Mobile Fleet',     'Various',      'HME-01',          'SN-FLEET-001',  NULL,         'A - Critical', 'Operating',          '2016-01-10', 72000),
    ('AST-1200', 'AST-1000', 'WA-PIL-MINE01-PROC',     'Dry Crushing & Screening Plant','Fixed Plant',      'Metso',        'Plant-01',        'SN-PLANT-001',  'WA-PL-8801', 'A - Critical', 'Operating',          '2015-06-20', 82000),
    ('AST-1101', 'AST-1100', 'WA-PIL-MINE01-HME-TRK01','Haul Truck 01',                 'Haul Truck',       'Caterpillar',  '793F',            'SN-CAT793-881', NULL,         'A - Critical', 'Operating',          '2018-04-15', 34200),
    ('AST-1102', 'AST-1100', 'WA-PIL-MINE01-HME-TRK02','Haul Truck 02',                 'Haul Truck',       'Caterpillar',  '793F',            'SN-CAT793-882', NULL,         'A - Critical', 'Down - Maintenance', '2018-05-02', 35100),
    ('AST-1103', 'AST-1100', 'WA-PIL-MINE01-HME-EXC01','Mining Excavator 01',           'Mining Excavator', 'Komatsu',      'PC5500-6',        'SN-KOM55-104',  'WA-CR-4412', 'A - Critical', 'Operating',          '2019-09-11', 28400),
    ('AST-1104', 'AST-1100', 'WA-PIL-MINE01-HME-DOZ01','Track Dozer 01',                'Track Dozer',      'Caterpillar',  'D11T',            'SN-CATD11-409', NULL,         'B - High',     'Operating',          '2020-02-18', 21500),
    ('AST-1105', 'AST-1100', 'WA-PIL-MINE01-HME-GRD01','Motor Grader 01',               'Motor Grader',     'Caterpillar',  '24M',             'SN-CAT24M-019', NULL,         'B - High',     'Standby',            '2021-07-22', 14200),
    ('AST-1201', 'AST-1200', 'WA-PIL-MINE01-PROC-CR01','Primary Gyratory Crusher',      'Gyratory Crusher', 'Metso',        'Superior 60-110', 'SN-MET-6011',   'WA-PV-9012', 'A - Critical', 'Operating',          '2015-07-01', 79500),
    ('AST-1202', 'AST-1200', 'WA-PIL-MINE01-PROC-CV01','Overland Conveyor CV01',        'Conveyor System',  'Thyssenkrupp', 'CV-2400',         'SN-TK-2401',    NULL,         'A - Critical', 'Operating',          '2015-07-15', 80100),
    ('AST-1203', 'AST-1200', 'WA-PIL-MINE01-PROC-SC01','Banana Vibrating Screen 01',    'Vibrating Screen', 'Schenck',      'SLB-3673',        'SN-SCH-992',    NULL,         'B - High',     'Operating',          '2017-11-05', 61000),
    ('AST-1204', 'AST-1200', 'WA-PIL-MINE01-PROC-PU01','Slurry Tailings Pump 01',       'Centrifugal Pump', 'Weir Minerals','Warman 550 MCR',  'SN-WAR-5501',   NULL,         'B - High',     'Operating',          '2019-03-30', 44300);
GO

-- 2.2 POPULATE INVENTORY & PROCUREMENT (WA Mining OEMs & AUD Pricing)
INSERT INTO dbo.InventoryProcurement
    (PartID, PartNumber, PartDescription, Category, WarehouseBin, StockOnHand, ReorderPoint, UnitCostAUD, LeadTimeDays, PreferredVendor, LastPurchaseOrder)
VALUES
    ('PRT-5001', 'CAT-388-9210',     'Main Hydraulic Piston Pump',             'Hydraulics', 'WH-A1-04', 3,  2,  28500.00, 21, 'WesTrac WA',        'PO-440192'),
    ('PRT-5002', 'CAT-1R-1808',      'High Efficiency Engine Oil Filter',      'Filtration', 'WH-B2-12', 85, 30, 68.50,    3,  'WesTrac WA',        'PO-440511'),
('PRT-5003', 'KOM-708-2L-00450', 'Swing Machinery Bearing Assembly',       'Drivetrain', 'WH-A3-01', 2,  2,  19200.00, 28, 'Komatsu Australia', 'PO-439880'),
('PRT-5004', 'MET-MM029481',     'Crusher Concave Manganese Liner Set',    'Wear Parts', 'YARD-C1',  4,  2,  42000.00, 35, 'Metso Outotec',     'PO-438910'),
('PRT-5005', 'TK-CV-8821',       'Heavy Duty Carry Idler Roller 1800mm',   'Conveyors',  'WH-C4-09', 40, 15, 410.00,   7,  'Fenner Dunlop',     'PO-440602'),
('PRT-5006', 'WAR-E4147-A05',    'High-Chrome Slurry Pump Impeller',       'Pumps',      'WH-A2-07', 5,  3,  8450.00,  14, 'Weir Minerals',     'PO-440115'),
('PRT-5007', 'CAT-6I-2505',      'Primary Air Cleaner Element',            'Filtration', 'WH-B2-15', 50, 20, 145.00,   3,  'WesTrac WA',        'PO-440511'),
('PRT-5008', 'SCH-EXC-440',      'Screen Exciter Gearbox Unit',            'Drivetrain', 'WH-A1-11', 2,  1,  15800.00, 21, 'Schenck Process',   'PO-439504'),
('PRT-5009', 'GEN-HOSE-2IN',     '2-Inch High Pressure Hydraulic Hose 10m','Hydraulics', 'WH-D1-02', 18, 8,  620.00,   5,  'Pirtek Pilbara',    'PO-440720'),
('PRT-5010', 'SKF-23244-CC',     'Spherical Roller Bearing',               'Bearings',   'WH-B1-03', 12, 6,  2350.00,  10, 'CBC Australia',     'PO-440331');
GO
-- 2.3 POPULATE PREVENTIVE & PREDICTIVE MAINTENANCE
INSERT INTO dbo.PreventivePredictiveMaintenance
(PMID, AssetID, MaintenanceStrategy, TaskDescription, FrequencyType, IntervalValue, LastCompletedDate, NextDueDate, ConditionMetric, ThresholdAlert, IsStatutory)
VALUES
('PM-2001', 'AST-1101', 'Preventive (Time/Meter)', '500hr Engine & Hydraulic Service',                'Operating Hours', 500,  '2026-11-10', '2026-12-10', 'Engine Hours',    'Every 500 hrs',    1),
('PM-2002', 'AST-1102', 'Predictive (Condition)',  'Final Drive Oil Particle & ICP Analysis',         'Operating Hours', 250,  '2026-11-18', '2026-12-05', 'Iron/Copper PPM', 'Fe > 120 ppm',     0),
('PM-2003', 'AST-1103', 'Preventive (Time/Meter)', '1000hr Boom & Stick NDT Crack Inspection',        'Operating Hours', 1000, '2026-10-15', '2026-12-15', 'Operating Hours', 'Every 1000 hrs',   1),
('PM-2004', 'AST-1201', 'Predictive (Condition)',  'Main Shaft Ultrasonic & Mantle Wear Scan',        'Calendar Days',   30,   '2026-11-05', '2026-12-05', 'Liner Thickness', '< 35mm remaining', 0),
('PM-2005', 'AST-1202', 'Predictive (Condition)',  'Drive Pulley Bearing Vibration & Thermography',   'Calendar Days',   14,   '2026-11-22', '2026-12-06', 'Velocity (mm/s)', '> 7.1 mm/s RMS',   0),
('PM-2006', 'AST-1203', 'Preventive (Time/Meter)', 'Exciter Oil Change & Deck Bolt Torque Check',     'Calendar Days',   28,   '2026-11-08', '2026-12-06', 'Calendar Days',   'Every 28 days',    1),
('PM-2007', 'AST-1204', 'Preventive (Time/Meter)', 'Gland Packing & Wet-End Clearance Adjustment',    'Calendar Days',   21,   '2026-11-14', '2026-12-05', 'Calendar Days',   'Every 21 days',    0),
('PM-2008', 'AST-1104', 'Preventive (Time/Meter)', '250hr Statutory Fire Suppression & Brake Test',   'Operating Hours', 250,  '2026-11-20', '2026-12-08', 'Operating Hours', 'Every 250 hrs',    1);
GO
-- 2.4 POPULATE WORK ORDER MANAGEMENT
INSERT INTO dbo.WorkOrderManagement
(WorkOrderID, AssetID, PMID, PrimaryPartID, WOType, Priority, WOStatus, WorkDescription, ISO_FailureCode, CreatedDate, CompletedDate, DowntimeHours, PartsQtyRequired)
VALUES
('WO-90001', 'AST-1101', 'PM-2001', 'PRT-5002', 'PM01 - Preventive', '3 - Routine',   'Completed',      'Execute 500hr scheduled engine oil and filter changeout',              'N/A - Scheduled',             '2026-11-08', '2026-11-10', 6.50,  4),
('WO-90002', 'AST-1102', NULL,      'PRT-5001', 'BD03 - Breakdown',  '1 - Emergency', 'In Progress',    'Loss of hoist hydraulic pressure; main piston pump failure',           'FM-HYD-04 (Internal Leak)',   '2026-12-02', NULL,         18.00, 1),
('WO-90003', 'AST-1201', 'PM-2004', 'PRT-5004', 'PD04 - Predictive', '4 - Shutdown',  'Scheduled',      'Replace worn crusher concave liners triggered by 3D laser scan',       'FM-WER-01 (Abrasive Wear)',   '2026-11-25', NULL,         0.00,  1),
('WO-90004', 'AST-1202', 'PM-2005', 'PRT-5005', 'PD04 - Predictive', '2 - Urgent',    'Completed',      'Replace seized carry idler rollers detected via acoustic sensor',      'FM-BRG-02 (Seized Bearing)',  '2026-11-23', '2026-11-24', 2.50,  6),
('WO-90005', 'AST-1103', NULL,      'PRT-5009', 'BD03 - Breakdown',  '1 - Emergency', 'Completed',      'Burst stick cylinder hydraulic hose during digging cycle',             'FM-HYD-01 (Rupture)',         '2026-11-19', '2026-11-19', 4.00,  2),
('WO-90006', 'AST-1204', 'PM-2007', 'PRT-5006', 'CM02 - Corrective', '2 - Urgent',    'Completed',      'Replace eroded slurry pump impeller due to drop in discharge pressure', 'FM-WER-03 (Erosion)',         '2026-11-15', '2026-11-16', 8.00,  1),
('WO-90007', 'AST-1203', 'PM-2006', 'PRT-5008', 'CM02 - Corrective', '2 - Urgent',    'Awaiting Parts', 'High temperature and abnormal noise on screen exciter drive',          'FM-MEC-05 (Gear Tooth Wear)', '2026-11-30', NULL,         5.50,  1),
('WO-90008', 'AST-1104', 'PM-2008', 'PRT-5007', 'PM01 - Preventive', '3 - Routine',   'Completed',      'Statutory 250hr safety inspection, brake test, and air filter swap',   'N/A - Scheduled',             '2026-11-19', '2026-11-20', 4.50,  2);
GO
-- 2.5 POPULATE RESOURCE & COST (Calculated Columns automatically compute Labor & Total AUD)
INSERT INTO dbo.ResourceAndCost
(CostEntryID, WorkOrderID, PartID, TechnicianID, TradeRole, CrewRoster, LaborHours, HourlyRateAUD, PartQtyUsed, MaterialCostAUD, CostCenter, PostingDate)
VALUES
('CST-70001', 'WO-90001', 'PRT-5002', 'TECH-101', 'Heavy Duty Diesel Fitter',       'Panel A (8:6 FIFO)', 6.50,  145.00, 4, 274.00,  'CC-4100-HME-TRUCKS',    '2026-11-10'),
('CST-70002', 'WO-90002', 'PRT-5001', 'TECH-101', 'Heavy Duty Diesel Fitter',       'Panel A (8:6 FIFO)', 14.00, 145.00, 1, 28500.00,'CC-4100-HME-TRUCKS',    '2026-12-03'),
('CST-70003', 'WO-90004', 'PRT-5005', 'TECH-102', 'Fixed Plant Mechanical Fitter',  'Panel B (8:6 FIFO)', 4.00,  140.00, 6, 2460.00, 'CC-5120-PROC-CONVEYING','2026-11-24'),
('CST-70004', 'WO-90005', 'PRT-5009', 'TECH-101', 'Heavy Duty Diesel Fitter',       'Panel A (8:6 FIFO)', 4.50,  145.00, 2, 1240.00, 'CC-4120-HME-DIGGERS',   '2026-11-19'),
('CST-70005', 'WO-90006', 'PRT-5006', 'TECH-102', 'Fixed Plant Mechanical Fitter',  'Panel B (8:6 FIFO)', 10.00, 140.00, 1, 8450.00, 'CC-5180-PROC-TAILINGS', '2026-11-16'),
('CST-70006', 'WO-90008', 'PRT-5007', 'TECH-103', 'HV Electrician / Instro',        'Panel A (8:6 FIFO)', 5.00,  155.00, 2, 290.00,  'CC-4150-HME-ANCILLARY', '2026-11-20');
GO
/* ============================================================================
3. DATA CUSTODIAN VALIDATION & MODULE DATASET EXTRACTION QUERIES
============================================================================ */
-- Extract Individual Module Datasets
SELECT * FROM dbo.AssetRegistry;
SELECT * FROM dbo.InventoryProcurement;
SELECT * FROM dbo.PreventivePredictiveMaintenance;
SELECT * FROM dbo.WorkOrderManagement;
SELECT * FROM dbo.ResourceAndCost;
GO
-- Cross-Module Integrity & Executive Maintenance Cost Report
SELECT
wo.WorkOrderID,
ar.FunctionalLocation,
ar.AssetName,
ar.Criticality,
wo.WOType,
wo.WOStatus,
inv.PartNumber,
inv.PartDescription,
rc.TradeRole,
rc.LaborHours,
rc.LaborCostAUD,
rc.MaterialCostAUD,
rc.TotalCostAUD,
rc.CostCenter
FROM dbo.WorkOrderManagement wo
INNER JOIN dbo.AssetRegistry ar
ON wo.AssetID = ar.AssetID
LEFT JOIN dbo.InventoryProcurement inv
ON wo.PrimaryPartID = inv.PartID
LEFT JOIN dbo.ResourceAndCost rc
ON wo.WorkOrderID = rc.WorkOrderID
ORDER BY wo.CreatedDate DESC;
GO


/* ============================================================================
   AUSTRALIAN MINING CMMS DATABASE ARCHITECTURE (MS-SQL SERVER / T-SQL)
   Role: Data Custodian - Mining Maintenance Systems (WA Operations)
   Modules: 
     1. Asset Registry
     2. Inventory & Procurement
     3. Preventive & Predictive Maintenance (PM/PdM)
     4. Work Order Management
     5. Resource & Cost
============================================================================ */

USE master;
GO

-- Drop database if it already exists for a clean build
IF EXISTS (SELECT name FROM sys.databases WHERE name = N'AustralianMiningCMMS')
BEGIN
    ALTER DATABASE AustralianMiningCMMS SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE AustralianMiningCMMS;
END
GO

CREATE DATABASE AustralianMiningCMMS;
GO

USE AustralianMiningCMMS;
GO

/* ============================================================================
   1. CREATE TABLES & RELATIONAL CONSTRAINTS
============================================================================ */

-- MODULE 1: ASSET REGISTRY
CREATE TABLE dbo.AssetRegistry (
    AssetID             VARCHAR(20)   NOT NULL PRIMARY KEY,
    ParentAssetID       VARCHAR(20)   NULL,
    FunctionalLocation  VARCHAR(50)   NOT NULL UNIQUE,
    AssetName           NVARCHAR(100) NOT NULL,
    AssetClass          VARCHAR(50)   NOT NULL,
    Manufacturer        VARCHAR(50)   NULL,
    Model               VARCHAR(50)   NULL,
    SerialNumber        VARCHAR(50)   NOT NULL UNIQUE,
    DEMIRS_PlantRegNo   VARCHAR(30)   NULL, -- WA Statutory Plant Registration
    Criticality         VARCHAR(20)   NOT NULL CHECK (Criticality IN ('A - Critical', 'B - High', 'C - Standard')),
    OperationalStatus   VARCHAR(25)   NOT NULL CHECK (OperationalStatus IN ('Operating', 'Standby', 'Down - Maintenance')),
    InstallDate         DATE          NOT NULL,
    CurrentEngineHours  INT           NOT NULL DEFAULT 0,
    CONSTRAINT FK_Asset_Parent FOREIGN KEY (ParentAssetID) REFERENCES dbo.AssetRegistry(AssetID)
);
GO

-- MODULE 2: INVENTORY & PROCUREMENT
CREATE TABLE dbo.InventoryProcurement (
    PartID              VARCHAR(20)    NOT NULL PRIMARY KEY,
    PartNumber          VARCHAR(50)    NOT NULL UNIQUE,
    PartDescription     NVARCHAR(150)  NOT NULL,
    Category            VARCHAR(50)    NOT NULL,
    WarehouseBin        VARCHAR(30)    NOT NULL,
    StockOnHand         INT            NOT NULL CHECK (StockOnHand >= 0),
    ReorderPoint        INT            NOT NULL CHECK (ReorderPoint >= 0),
    UnitCostAUD         DECIMAL(12, 2) NOT NULL CHECK (UnitCostAUD >= 0),
    LeadTimeDays        INT            NOT NULL,
    PreferredVendor     NVARCHAR(100)  NOT NULL,
    LastPurchaseOrder   VARCHAR(30)    NULL
);
GO

-- MODULE 3: PREVENTIVE & PREDICTIVE MAINTENANCE (PM / PdM)
CREATE TABLE dbo.PreventivePredictiveMaintenance (
    PMID                  VARCHAR(20)   NOT NULL PRIMARY KEY,
    AssetID               VARCHAR(20)   NOT NULL,
    MaintenanceStrategy   VARCHAR(30)   NOT NULL CHECK (MaintenanceStrategy IN ('Preventive (Time/Meter)', 'Predictive (Condition)')),
    TaskDescription       NVARCHAR(200) NOT NULL,
    FrequencyType         VARCHAR(25)   NOT NULL,
    IntervalValue         INT           NOT NULL,
    LastCompletedDate     DATE          NULL,
    NextDueDate           DATE          NOT NULL,
    ConditionMetric       VARCHAR(50)   NULL,
    ThresholdAlert        VARCHAR(50)   NULL,
    IsStatutory           BIT           NOT NULL DEFAULT 0, -- 1 = Statutory WA WHS Mines Regs
    CONSTRAINT FK_PM_Asset FOREIGN KEY (AssetID) REFERENCES dbo.AssetRegistry(AssetID)
);
GO

-- MODULE 4: WORK ORDER MANAGEMENT
CREATE TABLE dbo.WorkOrderManagement (
    WorkOrderID         VARCHAR(20)   NOT NULL PRIMARY KEY,
    AssetID             VARCHAR(20)   NOT NULL,
    PMID                VARCHAR(20)   NULL,     -- Nullable (Breakdowns/Corrective have no PM)
    PrimaryPartID       VARCHAR(20)   NULL,     -- Links to Inventory & Procurement
    WOType              VARCHAR(25)   NOT NULL CHECK (WOType IN ('PM01 - Preventive', 'CM02 - Corrective', 'BD03 - Breakdown', 'PD04 - Predictive')),
    Priority            VARCHAR(20)   NOT NULL CHECK (Priority IN ('1 - Emergency', '2 - Urgent', '3 - Routine', '4 - Shutdown')),
    WOStatus            VARCHAR(25)   NOT NULL CHECK (WOStatus IN ('Completed', 'In Progress', 'Scheduled', 'Awaiting Parts')),
    WorkDescription     NVARCHAR(250) NOT NULL,
    ISO_FailureCode     VARCHAR(50)   NULL,     -- Standardized ISO 14224 Failure Mode
    CreatedDate         DATE          NOT NULL,
    CompletedDate       DATE          NULL,
    DowntimeHours       DECIMAL(6, 2) NOT NULL DEFAULT 0.00,
    PartsQtyRequired    INT           NOT NULL DEFAULT 0,
    CONSTRAINT FK_WO_Asset FOREIGN KEY (AssetID) REFERENCES dbo.AssetRegistry(AssetID),
    CONSTRAINT FK_WO_PM    FOREIGN KEY (PMID) REFERENCES dbo.PreventivePredictiveMaintenance(PMID),
    CONSTRAINT FK_WO_Part  FOREIGN KEY (PrimaryPartID) REFERENCES dbo.InventoryProcurement(PartID)
);
GO

-- MODULE 5: RESOURCE & COST
CREATE TABLE dbo.ResourceAndCost (
    CostEntryID         VARCHAR(20)    NOT NULL PRIMARY KEY,
    WorkOrderID         VARCHAR(20)    NOT NULL,
    PartID              VARCHAR(20)    NULL,
    TechnicianID        VARCHAR(20)    NOT NULL,
    TradeRole           VARCHAR(60)    NOT NULL,
    CrewRoster          VARCHAR(30)    NOT NULL,
    LaborHours          DECIMAL(6, 2)  NOT NULL,
    HourlyRateAUD       DECIMAL(8, 2)  NOT NULL,
    LaborCostAUD        AS (CAST(LaborHours * HourlyRateAUD AS DECIMAL(12, 2))) PERSISTED,
    PartQtyUsed         INT            NOT NULL DEFAULT 0,
    MaterialCostAUD     DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    TotalCostAUD        AS (CAST((LaborHours * HourlyRateAUD) + MaterialCostAUD AS DECIMAL(12, 2))) PERSISTED,
    CostCenter          VARCHAR(30)    NOT NULL,
    PostingDate         DATE           NOT NULL,
    CONSTRAINT FK_Cost_WO   FOREIGN KEY (WorkOrderID) REFERENCES dbo.WorkOrderManagement(WorkOrderID),
    CONSTRAINT FK_Cost_Part FOREIGN KEY (PartID) REFERENCES dbo.InventoryProcurement(PartID)
);
GO

/* ============================================================================
   2. POPULATE REALISTIC AUSTRALIAN MINING DATA
============================================================================ */

-- 2.1 POPULATE ASSET REGISTRY (Pilbara Iron Ore Site Hierarchy)
INSERT INTO dbo.AssetRegistry 
    (AssetID, ParentAssetID, FunctionalLocation, AssetName, AssetClass, Manufacturer, Model, SerialNumber, DEMIRS_PlantRegNo, Criticality, OperationalStatus, InstallDate, CurrentEngineHours)
VALUES
    ('AST-1000', NULL,       'WA-PIL-MINE01',          'Pilbara Iron Ore Operations',   'Mine Site',        'N/A',          'Site-01',         'SN-SITE-001',   NULL,         'A - Critical', 'Operating',          '2015-03-12', 85000),
    ('AST-1100', 'AST-1000', 'WA-PIL-MINE01-HME',      'Heavy Mobile Equipment Fleet',  'Mobile Fleet',     'Various',      'HME-01',          'SN-FLEET-001',  NULL,         'A - Critical', 'Operating',          '2016-01-10', 72000),
    ('AST-1200', 'AST-1000', 'WA-PIL-MINE01-PROC',     'Dry Crushing & Screening Plant','Fixed Plant',      'Metso',        'Plant-01',        'SN-PLANT-001',  'WA-PL-8801', 'A - Critical', 'Operating',          '2015-06-20', 82000),
    ('AST-1101', 'AST-1100', 'WA-PIL-MINE01-HME-TRK01','Haul Truck 01',                 'Haul Truck',       'Caterpillar',  '793F',            'SN-CAT793-881', NULL,         'A - Critical', 'Operating',          '2018-04-15', 34200),
    ('AST-1102', 'AST-1100', 'WA-PIL-MINE01-HME-TRK02','Haul Truck 02',                 'Haul Truck',       'Caterpillar',  '793F',            'SN-CAT793-882', NULL,         'A - Critical', 'Down - Maintenance', '2018-05-02', 35100),
    ('AST-1103', 'AST-1100', 'WA-PIL-MINE01-HME-EXC01','Mining Excavator 01',           'Mining Excavator', 'Komatsu',      'PC5500-6',        'SN-KOM55-104',  'WA-CR-4412', 'A - Critical', 'Operating',          '2019-09-11', 28400),
    ('AST-1104', 'AST-1100', 'WA-PIL-MINE01-HME-DOZ01','Track Dozer 01',                'Track Dozer',      'Caterpillar',  'D11T',            'SN-CATD11-409', NULL,         'B - High',     'Operating',          '2020-02-18', 21500),
    ('AST-1105', 'AST-1100', 'WA-PIL-MINE01-HME-GRD01','Motor Grader 01',               'Motor Grader',     'Caterpillar',  '24M',             'SN-CAT24M-019', NULL,         'B - High',     'Standby',            '2021-07-22', 14200),
    ('AST-1201', 'AST-1200', 'WA-PIL-MINE01-PROC-CR01','Primary Gyratory Crusher',      'Gyratory Crusher', 'Metso',        'Superior 60-110', 'SN-MET-6011',   'WA-PV-9012', 'A - Critical', 'Operating',          '2015-07-01', 79500),
    ('AST-1202', 'AST-1200', 'WA-PIL-MINE01-PROC-CV01','Overland Conveyor CV01',        'Conveyor System',  'Thyssenkrupp', 'CV-2400',         'SN-TK-2401',    NULL,         'A - Critical', 'Operating',          '2015-07-15', 80100),
    ('AST-1203', 'AST-1200', 'WA-PIL-MINE01-PROC-SC01','Banana Vibrating Screen 01',    'Vibrating Screen', 'Schenck',      'SLB-3673',        'SN-SCH-992',    NULL,         'B - High',     'Operating',          '2017-11-05', 61000),
    ('AST-1204', 'AST-1200', 'WA-PIL-MINE01-PROC-PU01','Slurry Tailings Pump 01',       'Centrifugal Pump', 'Weir Minerals','Warman 550 MCR',  'SN-WAR-5501',   NULL,         'B - High',     'Operating',          '2019-03-30', 44300);
GO

-- 2.2 POPULATE INVENTORY & PROCUREMENT (WA Mining OEMs & AUD Pricing)
INSERT INTO dbo.InventoryProcurement
    (PartID, PartNumber, PartDescription, Category, WarehouseBin, StockOnHand, ReorderPoint, UnitCostAUD, LeadTimeDays, PreferredVendor, LastPurchaseOrder)
VALUES
    ('PRT-5001', 'CAT-388-9210',     'Main Hydraulic Piston Pump',             'Hydraulics', 'WH-A1-04', 3,  2,  28500.00, 21, 'WesTrac WA',        'PO-440192'),
Use code with caution.
('PRT-5002', 'CAT-1R-1808',      'High Efficiency Engine Oil Filter',      'Filtration', 'WH-B2-12', 85, 30, 68.50,    3,  'WesTrac WA',        'PO-440511'),
('PRT-5003', 'KOM-708-2L-00450', 'Swing Machinery Bearing Assembly',       'Drivetrain', 'WH-A3-01', 2,  2,  19200.00, 28, 'Komatsu Australia', 'PO-439880'),
('PRT-5004', 'MET-MM029481',     'Crusher Concave Manganese Liner Set',    'Wear Parts', 'YARD-C1',  4,  2,  42000.00, 35, 'Metso Outotec',     'PO-438910'),
('PRT-5005', 'TK-CV-8821',       'Heavy Duty Carry Idler Roller 1800mm',   'Conveyors',  'WH-C4-09', 40, 15, 410.00,   7,  'Fenner Dunlop',     'PO-440602'),
('PRT-5006', 'WAR-E4147-A05',    'High-Chrome Slurry Pump Impeller',       'Pumps',      'WH-A2-07', 5,  3,  8450.00,  14, 'Weir Minerals',     'PO-440115'),
('PRT-5007', 'CAT-6I-2505',      'Primary Air Cleaner Element',            'Filtration', 'WH-B2-15', 50, 20, 145.00,   3,  'WesTrac WA',        'PO-440511'),
('PRT-5008', 'SCH-EXC-440',      'Screen Exciter Gearbox Unit',            'Drivetrain', 'WH-A1-11', 2,  1,  15800.00, 21, 'Schenck Process',   'PO-439504'),
('PRT-5009', 'GEN-HOSE-2IN',     '2-Inch High Pressure Hydraulic Hose 10m','Hydraulics', 'WH-D1-02', 18, 8,  620.00,   5,  'Pirtek Pilbara',    'PO-440720'),
('PRT-5010', 'SKF-23244-CC',     'Spherical Roller Bearing',               'Bearings',   'WH-B1-03', 12, 6,  2350.00,  10, 'CBC Australia',     'PO-440331');
GO
-- 2.3 POPULATE PREVENTIVE & PREDICTIVE MAINTENANCE
INSERT INTO dbo.PreventivePredictiveMaintenance
(PMID, AssetID, MaintenanceStrategy, TaskDescription, FrequencyType, IntervalValue, LastCompletedDate, NextDueDate, ConditionMetric, ThresholdAlert, IsStatutory)
VALUES
('PM-2001', 'AST-1101', 'Preventive (Time/Meter)', '500hr Engine & Hydraulic Service',                'Operating Hours', 500,  '2026-11-10', '2026-12-10', 'Engine Hours',    'Every 500 hrs',    1),
('PM-2002', 'AST-1102', 'Predictive (Condition)',  'Final Drive Oil Particle & ICP Analysis',         'Operating Hours', 250,  '2026-11-18', '2026-12-05', 'Iron/Copper PPM', 'Fe > 120 ppm',     0),
('PM-2003', 'AST-1103', 'Preventive (Time/Meter)', '1000hr Boom & Stick NDT Crack Inspection',        'Operating Hours', 1000, '2026-10-15', '2026-12-15', 'Operating Hours', 'Every 1000 hrs',   1),
('PM-2004', 'AST-1201', 'Predictive (Condition)',  'Main Shaft Ultrasonic & Mantle Wear Scan',        'Calendar Days',   30,   '2026-11-05', '2026-12-05', 'Liner Thickness', '< 35mm remaining', 0),
('PM-2005', 'AST-1202', 'Predictive (Condition)',  'Drive Pulley Bearing Vibration & Thermography',   'Calendar Days',   14,   '2026-11-22', '2026-12-06', 'Velocity (mm/s)', '> 7.1 mm/s RMS',   0),
('PM-2006', 'AST-1203', 'Preventive (Time/Meter)', 'Exciter Oil Change & Deck Bolt Torque Check',     'Calendar Days',   28,   '2026-11-08', '2026-12-06', 'Calendar Days',   'Every 28 days',    1),
('PM-2007', 'AST-1204', 'Preventive (Time/Meter)', 'Gland Packing & Wet-End Clearance Adjustment',    'Calendar Days',   21,   '2026-11-14', '2026-12-05', 'Calendar Days',   'Every 21 days',    0),
('PM-2008', 'AST-1104', 'Preventive (Time/Meter)', '250hr Statutory Fire Suppression & Brake Test',   'Operating Hours', 250,  '2026-11-20', '2026-12-08', 'Operating Hours', 'Every 250 hrs',    1);
GO
-- 2.4 POPULATE WORK ORDER MANAGEMENT
INSERT INTO dbo.WorkOrderManagement
(WorkOrderID, AssetID, PMID, PrimaryPartID, WOType, Priority, WOStatus, WorkDescription, ISO_FailureCode, CreatedDate, CompletedDate, DowntimeHours, PartsQtyRequired)
VALUES
('WO-90001', 'AST-1101', 'PM-2001', 'PRT-5002', 'PM01 - Preventive', '3 - Routine',   'Completed',      'Execute 500hr scheduled engine oil and filter changeout',              'N/A - Scheduled',             '2026-11-08', '2026-11-10', 6.50,  4),
('WO-90002', 'AST-1102', NULL,      'PRT-5001', 'BD03 - Breakdown',  '1 - Emergency', 'In Progress',    'Loss of hoist hydraulic pressure; main piston pump failure',           'FM-HYD-04 (Internal Leak)',   '2026-12-02', NULL,         18.00, 1),
('WO-90003', 'AST-1201', 'PM-2004', 'PRT-5004', 'PD04 - Predictive', '4 - Shutdown',  'Scheduled',      'Replace worn crusher concave liners triggered by 3D laser scan',       'FM-WER-01 (Abrasive Wear)',   '2026-11-25', NULL,         0.00,  1),
('WO-90004', 'AST-1202', 'PM-2005', 'PRT-5005', 'PD04 - Predictive', '2 - Urgent',    'Completed',      'Replace seized carry idler rollers detected via acoustic sensor',      'FM-BRG-02 (Seized Bearing)',  '2026-11-23', '2026-11-24', 2.50,  6),
('WO-90005', 'AST-1103', NULL,      'PRT-5009', 'BD03 - Breakdown',  '1 - Emergency', 'Completed',      'Burst stick cylinder hydraulic hose during digging cycle',             'FM-HYD-01 (Rupture)',         '2026-11-19', '2026-11-19', 4.00,  2),
('WO-90006', 'AST-1204', 'PM-2007', 'PRT-5006', 'CM02 - Corrective', '2 - Urgent',    'Completed',      'Replace eroded slurry pump impeller due to drop in discharge pressure', 'FM-WER-03 (Erosion)',         '2026-11-15', '2026-11-16', 8.00,  1),
('WO-90007', 'AST-1203', 'PM-2006', 'PRT-5008', 'CM02 - Corrective', '2 - Urgent',    'Awaiting Parts', 'High temperature and abnormal noise on screen exciter drive',          'FM-MEC-05 (Gear Tooth Wear)', '2026-11-30', NULL,         5.50,  1),
('WO-90008', 'AST-1104', 'PM-2008', 'PRT-5007', 'PM01 - Preventive', '3 - Routine',   'Completed',      'Statutory 250hr safety inspection, brake test, and air filter swap',   'N/A - Scheduled',             '2026-11-19', '2026-11-20', 4.50,  2);
GO
-- 2.5 POPULATE RESOURCE & COST (Calculated Columns automatically compute Labor & Total AUD)
INSERT INTO dbo.ResourceAndCost
(CostEntryID, WorkOrderID, PartID, TechnicianID, TradeRole, CrewRoster, LaborHours, HourlyRateAUD, PartQtyUsed, MaterialCostAUD, CostCenter, PostingDate)
VALUES
('CST-70001', 'WO-90001', 'PRT-5002', 'TECH-101', 'Heavy Duty Diesel Fitter',       'Panel A (8:6 FIFO)', 6.50,  145.00, 4, 274.00,  'CC-4100-HME-TRUCKS',    '2026-11-10'),
('CST-70002', 'WO-90002', 'PRT-5001', 'TECH-101', 'Heavy Duty Diesel Fitter',       'Panel A (8:6 FIFO)', 14.00, 145.00, 1, 28500.00,'CC-4100-HME-TRUCKS',    '2026-12-03'),
('CST-70003', 'WO-90004', 'PRT-5005', 'TECH-102', 'Fixed Plant Mechanical Fitter',  'Panel B (8:6 FIFO)', 4.00,  140.00, 6, 2460.00, 'CC-5120-PROC-CONVEYING','2026-11-24'),
('CST-70004', 'WO-90005', 'PRT-5009', 'TECH-101', 'Heavy Duty Diesel Fitter',       'Panel A (8:6 FIFO)', 4.50,  145.00, 2, 1240.00, 'CC-4120-HME-DIGGERS',   '2026-11-19'),
('CST-70005', 'WO-90006', 'PRT-5006', 'TECH-102', 'Fixed Plant Mechanical Fitter',  'Panel B (8:6 FIFO)', 10.00, 140.00, 1, 8450.00, 'CC-5180-PROC-TAILINGS', '2026-11-16'),
('CST-70006', 'WO-90008', 'PRT-5007', 'TECH-103', 'HV Electrician / Instro',        'Panel A (8:6 FIFO)', 5.00,  155.00, 2, 290.00,  'CC-4150-HME-ANCILLARY', '2026-11-20')
GO
/* ============================================================================
3. DATA CUSTODIAN VALIDATION & MODULE DATASET EXTRACTION QUERIES
============================================================================ */
-- Extract Individual Module Datasets
SELECT * FROM dbo.AssetRegistry;
SELECT * FROM dbo.InventoryProcurement;
SELECT * FROM dbo.PreventivePredictiveMaintenance;
SELECT * FROM dbo.WorkOrderManagement;
SELECT * FROM dbo.ResourceAndCost;
GO
-- Cross-Module Integrity & Executive Maintenance Cost Report
SELECT
wo.WorkOrderID,
ar.FunctionalLocation,
ar.AssetName,
ar.Criticality,
wo.WOType,
wo.WOStatus,
inv.PartNumber,
inv.PartDescription,
rc.TradeRole,
rc.LaborHours,
rc.LaborCostAUD,
rc.MaterialCostAUD,
rc.TotalCostAUD,
rc.CostCenter
FROM dbo.WorkOrderManagement wo
INNER JOIN dbo.AssetRegistry ar
ON wo.AssetID = ar.AssetID
LEFT JOIN dbo.InventoryProcurement inv
ON wo.PrimaryPartID = inv.PartID
LEFT JOIN dbo.ResourceAndCost rc
ON wo.WorkOrderID = rc.WorkOrderID
ORDER BY wo.CreatedDate DESC;
GO


/***** 
1. Recursive CTE for Asset Hierarchy Cost Roll-Ups

Because AssetRegistry uses a self-referencing ParentAssetID, you can use a Common Table Expression (CTE) to roll up total maintenance spend (labor + materials) from individual trucks or crushers up to the fleet, plant, and entire mine site.  *****/


USE AustralianMiningCMMS;
GO

WITH AssetHierarchyCTE AS (
    -- Anchor: Top-level Mine Site
    SELECT 
        AssetID,
        ParentAssetID,
        FunctionalLocation,
        AssetName,
        0 AS HierarchyLevel,
        CAST(AssetName AS NVARCHAR(500)) AS HierarchyPath
    FROM dbo.AssetRegistry
    WHERE ParentAssetID IS NULL

    UNION ALL

    -- Recursive: Child Fleets, Plants, and Equipment
    SELECT 
        child.AssetID,
        child.ParentAssetID,
        child.FunctionalLocation,
        child.AssetName,
        parent.HierarchyLevel + 1,
        CAST(parent.HierarchyPath + ' > ' + child.AssetName AS NVARCHAR(500))
    FROM dbo.AssetRegistry child
    INNER JOIN AssetHierarchyCTE parent 
        ON child.ParentAssetID = parent.AssetID
)
SELECT 
    h.HierarchyLevel,
    h.FunctionalLocation,
    h.AssetName,
    h.HierarchyPath,
    COUNT(DISTINCT wo.WorkOrderID) AS DirectWorkOrders,
    ISNULL(SUM(rc.TotalCostAUD), 0.00) AS DirectMaintenanceCostAUD
FROM AssetHierarchyCTE h
LEFT JOIN dbo.WorkOrderManagement wo 
    ON h.AssetID = wo.AssetID
LEFT JOIN dbo.ResourceAndCost rc 
    ON wo.WorkOrderID = rc.WorkOrderID
GROUP BY 
    h.HierarchyLevel, 
    h.FunctionalLocation, 
    h.AssetName, 
    h.HierarchyPath
ORDER BY h.FunctionalLocation;
GO

/*****************
2. Real-Time Inventory Deduction Trigger (TR_DeductStockOnIssue)

In a live CMMS, issuing parts to a work order immediately updates warehouse stock levels and flags items that breach their Reorder Point (ROP). This AFTER INSERT trigger automates stock control inside SQL Server.****************/

CREATE OR ALTER TRIGGER dbo.TR_DeductStockOnIssue
ON dbo.ResourceAndCost
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;

    -- Prevent negative inventory if stock on hand is insufficient
    IF EXISTS (
        SELECT 1
        FROM inserted i
        INNER JOIN dbo.InventoryProcurement inv ON i.PartID = inv.PartID
        WHERE i.PartID IS NOT NULL 
          AND inv.StockOnHand < i.PartQtyUsed
    )
    BEGIN
        RAISERROR ('Data Custodian Error: Insufficient StockOnHand in warehouse to fulfill part issue.', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END

    -- Deduct issued quantity from InventoryProcurement
    UPDATE inv
    SET inv.StockOnHand = inv.StockOnHand - i.PartQtyUsed
    FROM dbo.InventoryProcurement inv
    INNER JOIN inserted i ON inv.PartID = i.PartID
    WHERE i.PartID IS NOT NULL 
      AND i.PartQtyUsed > 0;
END;
GO

/******
3. Statutory WA Compliance & Reorder Alert Views

As a Data Custodian in Western Australia (operating under the Work Health and Safety (Mines) Regulations 2022 / WorkSafe Mines Safety), maintaining audit-ready views for statutory plant inspections and critical spares prevents compliance breaches and stockouts.******/

-- View 1: Statutory Plant & Overdue Inspection Audit (WA Mines Safety Compliance)
CREATE OR ALTER VIEW dbo.vw_StatutoryComplianceAudit AS
SELECT 
    ar.FunctionalLocation,
    ar.AssetName,
    ar.DEMIRS_PlantRegNo,
    ar.Criticality,
    pm.PMID,
    pm.TaskDescription,
    pm.LastCompletedDate,
    pm.NextDueDate,
    DATEDIFF(DAY, GETDATE(), pm.NextDueDate) AS DaysUntilDue,
    CASE 
        WHEN pm.NextDueDate < CAST(GETDATE() AS DATE) THEN 'OVERDUE - NON-COMPLIANT'
        WHEN DATEDIFF(DAY, GETDATE(), pm.NextDueDate) <= 7 THEN 'DUE WITHIN 7 DAYS'
        ELSE 'COMPLIANT'
    END AS StatutoryStatus
FROM dbo.PreventivePredictiveMaintenance pm
INNER JOIN dbo.AssetRegistry ar ON pm.AssetID = ar.AssetID
WHERE pm.IsStatutory = 1;
GO

-- View 2: Warehouse Procurement Reorder Alert
CREATE OR ALTER VIEW dbo.vw_ProcurementReorderAlerts AS
SELECT 
    PartID,
    PartNumber,
    PartDescription,
    Category,
    WarehouseBin,
    StockOnHand,
    ReorderPoint,
    (ReorderPoint - StockOnHand) AS DeficitQty,
    UnitCostAUD,
    LeadTimeDays,
    PreferredVendor
FROM dbo.InventoryProcurement
WHERE StockOnHand <= ReorderPoint;
GO


/************ Run this script in SSMS or Azure Data Studio to create and execute the bulk data generator. By default, it generates 1,200 historical Work Orders (along with matching Resource & Cost entries) distributed over the past 12 months (up to December 2026). ************/

USE AustralianMiningCMMS;
GO

CREATE OR ALTER PROCEDURE dbo.usp_GenerateHistoricalCMMSData
    @NumWorkOrders INT = 1200,
    @MonthsBack    INT = 12
AS
BEGIN
    SET NOCOUNT ON;

    -- Disable inventory deduction trigger during historical backfill so warehouse stock doesn't drop below 0
    IF OBJECT_ID('dbo.TR_DeductStockOnIssue', 'TR') IS NOT NULL
        DISABLE TRIGGER dbo.TR_DeductStockOnIssue ON dbo.ResourceAndCost;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @i INT = 1;
        DECLARE @MaxWO INT;
        DECLARE @MaxCost INT;

        -- Determine starting numeric offsets so new IDs never collide with existing rows
        SELECT @MaxWO = ISNULL(MAX(CAST(SUBSTRING(WorkOrderID, 4, 10) AS INT)), 90000)
        FROM dbo.WorkOrderManagement;

        SELECT @MaxCost = ISNULL(MAX(CAST(SUBSTRING(CostEntryID, 5, 10) AS INT)), 70000)
        FROM dbo.ResourceAndCost;

        -- Temporary table holding maintainable child assets (exclude site/fleet summary nodes)
        DECLARE @MaintainableAssets TABLE (
            RowNum INT IDENTITY(1,1),
            AssetID VARCHAR(20),
            CostCenter VARCHAR(30)
        );

        INSERT INTO @MaintainableAssets (AssetID, CostCenter)
        SELECT 
            AssetID,
            CASE 
                WHEN AssetClass = 'Haul Truck'       THEN 'CC-4100-HME-TRUCKS'
                WHEN AssetClass = 'Mining Excavator' THEN 'CC-4120-HME-DIGGERS'
                WHEN AssetClass IN ('Track Dozer', 'Motor Grader') THEN 'CC-4150-HME-ANCILLARY'
                WHEN AssetClass = 'Gyratory Crusher' THEN 'CC-5100-PROC-CRUSHING'
                WHEN AssetClass = 'Conveyor System'  THEN 'CC-5120-PROC-CONVEYING'
                WHEN AssetClass = 'Vibrating Screen' THEN 'CC-5130-PROC-SCREENING'
                ELSE 'CC-5180-PROC-TAILINGS'
            END
        FROM dbo.AssetRegistry
        WHERE ParentAssetID IN ('AST-1100', 'AST-1200');

        DECLARE @AssetCount INT = (SELECT COUNT(*) FROM @MaintainableAssets);

        -- Temporary table holding spare parts
        DECLARE @PartsList TABLE (
            RowNum INT IDENTITY(1,1),
            PartID VARCHAR(20),
            UnitCostAUD DECIMAL(12,2)
        );

        INSERT INTO @PartsList (PartID, UnitCostAUD)
        SELECT PartID, UnitCostAUD FROM dbo.InventoryProcurement;

        DECLARE @PartCount INT = (SELECT COUNT(*) FROM @PartsList);

        -- Loop to generate historical Work Orders and linked Cost Entries
        WHILE @i <= @NumWorkOrders
        BEGIN
            DECLARE @NewWOID VARCHAR(20) = 'WO-' + CAST(@MaxWO + @i AS VARCHAR(10));
            DECLARE @NewCostID VARCHAR(20) = 'CST-' + CAST(@MaxCost + @i AS VARCHAR(10));

            -- Pick random maintainable asset
            DECLARE @RandAssetRow INT = ABS(CHECKSUM(NEWID())) % @AssetCount + 1;
            DECLARE @AssetID VARCHAR(20);
            DECLARE @CostCenter VARCHAR(30);
            SELECT @AssetID = AssetID, @CostCenter = CostCenter 
            FROM @MaintainableAssets WHERE RowNum = @RandAssetRow;

            -- Pick random spare part
            DECLARE @RandPartRow INT = ABS(CHECKSUM(NEWID())) % @PartCount + 1;
            DECLARE @PartID VARCHAR(20);
            DECLARE @UnitPrice DECIMAL(12,2);
            SELECT @PartID = PartID, @UnitPrice = UnitCostAUD 
            FROM @PartsList WHERE RowNum = @RandPartRow;

            -- Pick matching PM schedule if available
            DECLARE @PMID VARCHAR(20) = NULL;
            SELECT TOP 1 @PMID = PMID 
            FROM dbo.PreventivePredictiveMaintenance 
            WHERE AssetID = @AssetID ORDER BY NEWID();

            -- Realistic WA Mining Work Order Type Distribution (50% PM, 25% CM, 15% BD, 10% PdM)
            DECLARE @TypeRoll INT = ABS(CHECKSUM(NEWID())) % 100;
            DECLARE @WOType VARCHAR(25);
            DECLARE @Priority VARCHAR(20);
            DECLARE @FailureCode VARCHAR(50);
            DECLARE @Desc NVARCHAR(250);

            IF @TypeRoll < 50
            BEGIN
                SET @WOType = 'PM01 - Preventive';
                SET @Priority = '3 - Routine';
                SET @FailureCode = 'N/A - Scheduled';
                SET @Desc = 'Scheduled OEM preventive service, fluid sampling, and safety check';
            END
            ELSE IF @TypeRoll < 75
            BEGIN
                SET @WOType = 'CM02 - Corrective';
                SET @Priority = '2 - Urgent';
                SET @FailureCode = 'FM-WER-01 (Abrasive Wear)';
                SET @Desc = 'Corrective component replacement identified during routine inspection';
                SET @PMID = NULL;
            END
            ELSE IF @TypeRoll < 90
            BEGIN
                SET @WOType = 'BD03 - Breakdown';
                SET @Priority = '1 - Emergency';
                SET @FailureCode = 'FM-HYD-04 (Component Failure)';
                SET @Desc = 'Unplanned operational breakdown requiring immediate field response';
                SET @PMID = NULL;
            END
            ELSE
            BEGIN
                SET @WOType = 'PD04 - Predictive';
                SET @Priority = '4 - Shutdown';
                SET @FailureCode = 'FM-BRG-02 (Vibration Alert)';
                SET @Desc = 'Condition-based intervention triggered by online vibration/oil telemetry';
            END

            -- Random historical date within @MonthsBack from current date (2026-12-04)
            DECLARE @DaysAgo INT = ABS(CHECKSUM(NEWID())) % (@MonthsBack * 30);
            DECLARE @CreatedDate DATE = DATEADD(DAY, -@DaysAgo, CAST(GETDATE() AS DATE));
            
            -- Status: Older than 14 days are Completed; recent ones have mixed statuses
            DECLARE @WOStatus VARCHAR(25);
            DECLARE @CompletedDate DATE = NULL;
            DECLARE @DowntimeHours DECIMAL(6,2);

            IF @DaysAgo > 14
            BEGIN
                SET @WOStatus = 'Completed';
                SET @CompletedDate = DATEADD(DAY, ABS(CHECKSUM(NEWID())) % 4, @CreatedDate);
            END
            ELSE
            BEGIN
                DECLARE @StatRoll INT = ABS(CHECKSUM(NEWID())) % 3;
                SET @WOStatus = CASE @StatRoll 
                                    WHEN 0 THEN 'In Progress' 
                                    WHEN 1 THEN 'Scheduled' 
                                    ELSE 'Awaiting Parts' 
                                END;
            END

            -- Realistic downtime & parts quantity
            SET @DowntimeHours = CASE 
                                    WHEN @WOType = 'BD03 - Breakdown' THEN CAST((ABS(CHECKSUM(NEWID())) % 18 + 3) + 0.5 AS DECIMAL(6,2))
                                    WHEN @WOType = 'PM01 - Preventive' THEN CAST((ABS(CHECKSUM(NEWID())) % 8 + 2) AS DECIMAL(6,2))
                                    ELSE CAST((ABS(CHECKSUM(NEWID())) % 10 + 1) AS DECIMAL(6,2))
                                 END;

            DECLARE @PartsQty INT = CASE WHEN @UnitPrice > 10000 THEN 1 ELSE (ABS(CHECKSUM(NEWID())) % 4 + 1) END;

            -- Insert Work Order
            INSERT INTO dbo.WorkOrderManagement (
                WorkOrderID, AssetID, PMID, PrimaryPartID, WOType, Priority, WOStatus,
                WorkDescription, ISO_FailureCode, CreatedDate, CompletedDate, DowntimeHours, PartsQtyRequired
            )
            VALUES (
                @NewWOID, @AssetID, @PMID, @PartID, @WOType, @Priority, @WOStatus,
                @Desc, @FailureCode, @CreatedDate, @CompletedDate, @DowntimeHours, @PartsQty
            );

            -- Insert Resource & Cost record for Completed or In Progress Work Orders
            IF @WOStatus IN ('Completed', 'In Progress')
            BEGIN
                DECLARE @TradeRoll INT = ABS(CHECKSUM(NEWID())) % 5;
                DECLARE @TechID VARCHAR(20);
                DECLARE @TradeRole VARCHAR(60);
                DECLARE @Roster VARCHAR(30);
                DECLARE @Rate DECIMAL(8,2);

                SELECT 
                    @TechID    = CASE @TradeRoll WHEN 0 THEN 'TECH-101' WHEN 1 THEN 'TECH-102' WHEN 2 THEN 'TECH-103' WHEN 3 THEN 'TECH-104' ELSE 'TECH-105' END,
                    @TradeRole = CASE @TradeRoll WHEN 0 THEN 'Heavy Duty Diesel Fitter' WHEN 1 THEN 'Fixed Plant Mechanical Fitter' WHEN 2 THEN 'HV Electrician / Instro' WHEN 3 THEN 'Condition Monitoring Analyst' ELSE 'Boilermaker / Welder' END,
                    @Roster    = CASE WHEN @TradeRoll IN (0, 2) THEN 'Panel A (8:6 FIFO)' WHEN @TradeRoll IN (1, 4) THEN 'Panel B (8:6 FIFO)' ELSE 'Day Shift (5:2)' END,
                    @Rate      = CASE @TradeRoll WHEN 0 THEN 145.00 WHEN 1 THEN 140.00 WHEN 2 THEN 155.00 WHEN 3 THEN 135.00 ELSE 142.00 END;

                DECLARE @LaborHours DECIMAL(6,2) = CAST((ABS(CHECKSUM(NEWID())) % 14 + 2) + 0.5 AS DECIMAL(6,2));
                DECLARE @QtyUsed INT = CASE WHEN @WOStatus = 'Completed' THEN @PartsQty ELSE 0 END;
                DECLARE @MatCost DECIMAL(12,2) = CAST(@QtyUsed * @UnitPrice AS DECIMAL(12,2));
                DECLARE @PostDate DATE = ISNULL(@CompletedDate, @CreatedDate);

                INSERT INTO dbo.ResourceAndCost (
                    CostEntryID, WorkOrderID, PartID, TechnicianID, TradeRole, CrewRoster,
                    LaborHours, HourlyRateAUD, PartQtyUsed, MaterialCostAUD, CostCenter, PostingDate
                )
                VALUES (
                    @NewCostID, @NewWOID, CASE WHEN @QtyUsed > 0 THEN @PartID ELSE NULL END,
                    @TechID, @TradeRole, @Roster, @LaborHours, @Rate, @QtyUsed, @MatCost, @CostCenter, @PostDate
                );
            END

            SET @i = @i + 1;
        END

        COMMIT TRANSACTION;
        PRINT 'Successfully generated ' + CAST(@NumWorkOrders AS VARCHAR(10)) + ' historical Work Orders and linked Cost records.';
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;

    -- Re-enable inventory trigger for live operations
    IF OBJECT_ID('dbo.TR_DeductStockOnIssue', 'TR') IS NOT NULL
ENABLE TRIGGER dbo.TR_DeductStockOnIssue ON dbo.ResourceAndCost;
END;
GO
/* ============================================================================
EXECUTE STORED PROCEDURE & VERIFY BULK DATASET
============================================================================ */
EXEC dbo.usp_GenerateHistoricalCMMSData @NumWorkOrders = 1200, @MonthsBack = 12;
GO
-- Summary Check by Month & Work Order Type (Ready for Power BI / Analytics)
SELECT
FORMAT(wo.CreatedDate, 'yyyy-MM') AS YearMonth,
wo.WOType,
COUNT(wo.WorkOrderID) AS TotalWorkOrders,
SUM(wo.DowntimeHours) AS TotalDowntimeHours,
ISNULL(SUM(rc.TotalCostAUD), 0.00) AS TotalSpendAUD
FROM dbo.WorkOrderManagement wo
LEFT JOIN dbo.ResourceAndCost rc ON wo.WorkOrderID = rc.WorkOrderID
GROUP BY FORMAT(wo.CreatedDate, 'yyyy-MM'), wo.WOType
ORDER BY YearMonth DESC, wo.WOType;
GO


/****** 
1. Multi-Part Bridge Table (dbo.WorkOrderMaterials)

In real-world mining maintenance (such as a CAT 793F 500-hour service), a single work order requires multiple distinct parts—engine oil filters, air elements, hydraulic hoses, and bearings. Adding dbo.WorkOrderMaterials normalizes your schema into a true enterprise many-to-many structure.*******/

USE AustralianMiningCMMS;
GO

-- Create the Bridge Table linking Work Orders to Multiple Inventory Parts
CREATE TABLE dbo.WorkOrderMaterials (
    MaterialLineID      INT IDENTITY(1,1) PRIMARY KEY,
    WorkOrderID         VARCHAR(20)    NOT NULL,
    PartID              VARCHAR(20)    NOT NULL,
    QuantityIssued      INT            NOT NULL CHECK (QuantityIssued > 0),
    UnitCostAtIssueAUD  DECIMAL(12, 2) NOT NULL,
    ExtendedCostAUD     AS (CAST(QuantityIssued * UnitCostAtIssueAUD AS DECIMAL(12, 2))) PERSISTED,
    IssuedDate          DATE           NOT NULL DEFAULT CAST(GETDATE() AS DATE),
    IssuedByStoreman    VARCHAR(50)    NOT NULL DEFAULT 'Site Warehouse Pilbara',
    CONSTRAINT FK_WOMat_WO   FOREIGN KEY (WorkOrderID) REFERENCES dbo.WorkOrderManagement(WorkOrderID),
    CONSTRAINT FK_WOMat_Part FOREIGN KEY (PartID)      REFERENCES dbo.InventoryProcurement(PartID)
);
GO

-- Trigger: Automatically deduct warehouse StockOnHand whenever a line item is issued
CREATE OR ALTER TRIGGER dbo.TR_DeductMultiPartStock
ON dbo.WorkOrderMaterials
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (
        SELECT 1
        FROM inserted i
        INNER JOIN dbo.InventoryProcurement inv ON i.PartID = inv.PartID
        WHERE inv.StockOnHand < i.QuantityIssued
    )
    BEGIN
        RAISERROR ('Warehouse Error: Insufficient StockOnHand for one or more line items.', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END

    UPDATE inv
    SET inv.StockOnHand = inv.StockOnHand - i.QuantityIssued
    FROM dbo.InventoryProcurement inv
    INNER JOIN inserted i ON inv.PartID = i.PartID;
END;
GO

-- Sample Multi-Part Issue for a 500hr Haul Truck Service (WO-90001)
INSERT INTO dbo.WorkOrderMaterials (WorkOrderID, PartID, QuantityIssued, UnitCostAtIssueAUD, IssuedDate)
VALUES
    ('WO-90001', 'PRT-5002', 4, 68.50,  '2026-11-10'), -- 4x Engine Oil Filters
    ('WO-90001', 'PRT-5007', 2, 145.00, '2026-11-10'), -- 2x Primary Air Elements
    ('WO-90001', 'PRT-5009', 1, 620.00, '2026-11-10'); -- 1x Hydraulic Hose
GO

/****** 
2. Power BI Executive KPI Views (MTBF, MTTR & PM Compliance)

These two T-SQL views pre-calculate standard mining reliability metrics (aligned with ISO 14224 and SMRP best practices) so you can connect Power BI directly to SQL Server without writing complex DAX formulas.*******/

-- VIEW 1: Asset Reliability KPIs (MTBF, MTTR, Availability & Total Spend)
CREATE OR ALTER VIEW dbo.vw_PowerBI_AssetReliabilityKPIs AS
WITH AssetWorkStats AS (
    SELECT 
        ar.AssetID,
        ar.FunctionalLocation,
        ar.AssetName,
        ar.AssetClass,
        ar.Criticality,
        ar.CurrentEngineHours,
        COUNT(wo.WorkOrderID) AS TotalWorkOrders,
        SUM(CASE WHEN wo.WOType = 'BD03 - Breakdown' THEN 1 ELSE 0 END) AS BreakdownCount,
        SUM(CASE WHEN wo.WOType = 'BD03 - Breakdown' THEN wo.DowntimeHours ELSE 0 END) AS BreakdownDowntimeHours,
        SUM(wo.DowntimeHours) AS TotalDowntimeHours,
        ISNULL(SUM(rc.TotalCostAUD), 0.00) AS TotalMaintenanceSpendAUD
    FROM dbo.AssetRegistry ar
    LEFT JOIN dbo.WorkOrderManagement wo 
        ON ar.AssetID = wo.AssetID AND wo.WOStatus = 'Completed'
    LEFT JOIN dbo.ResourceAndCost rc 
        ON wo.WorkOrderID = rc.WorkOrderID
    WHERE ar.ParentAssetID IN ('AST-1100', 'AST-1200') -- Maintainable equipment only
    GROUP BY 
        ar.AssetID, ar.FunctionalLocation, ar.AssetName, 
        ar.AssetClass, ar.Criticality, ar.CurrentEngineHours
)
SELECT 
    AssetID,
    FunctionalLocation,
    AssetName,
    AssetClass,
    Criticality,
    CurrentEngineHours,
    TotalWorkOrders,
    BreakdownCount,
    TotalDowntimeHours,
    -- Mean Time To Repair (MTTR in Hours)
    CAST(
        CASE WHEN BreakdownCount > 0 
             THEN BreakdownDowntimeHours / BreakdownCount 
             ELSE 0.00 
        END AS DECIMAL(10, 2)
    ) AS MTTR_Hours,
    -- Mean Time Between Failures (MTBF in Operating Hours)
    CAST(
        CASE WHEN BreakdownCount > 0 
             THEN CAST(CurrentEngineHours AS DECIMAL(12,2)) / BreakdownCount 
             ELSE CAST(CurrentEngineHours AS DECIMAL(12,2)) 
        END AS DECIMAL(10, 1)
    ) AS MTBF_Hours,
    TotalMaintenanceSpendAUD
FROM AssetWorkStats;
GO

-- VIEW 2: Monthly PM Compliance % & Reactive vs. Proactive Ratio
CREATE OR ALTER VIEW dbo.vw_PowerBI_MonthlyMaintenanceKPIs AS
SELECT 
    FORMAT(CreatedDate, 'yyyy-MM') AS YearMonth,
    COUNT(WorkOrderID) AS TotalWorkOrders,
    -- Proactive (PM + PdM) vs Reactive (BD + CM)
    SUM(CASE WHEN WOType IN ('PM01 - Preventive', 'PD04 - Predictive') THEN 1 ELSE 0 END) AS ProactiveWOCount,
    SUM(CASE WHEN WOType IN ('BD03 - Breakdown', 'CM02 - Corrective') THEN 1 ELSE 0 END) AS ReactiveWOCount,
    -- PM Compliance % (Completed PMs out of Total Scheduled/Completed PMs)
    CAST(
        100.0 * SUM(CASE WHEN WOType = 'PM01 - Preventive' AND WOStatus = 'Completed' THEN 1 ELSE 0 END) /
        NULLIF(SUM(CASE WHEN WOType = 'PM01 - Preventive' THEN 1 ELSE 0 END), 0)
    AS DECIMAL(5, 2)) AS PM_Compliance_Pct,
    SUM(DowntimeHours) AS MonthlyDowntimeHours
FROM dbo.WorkOrderManagement
GROUP BY FORMAT(CreatedDate, 'yyyy-MM');
GO

--- Verification script
SELECT * FROM dbo.vw_PowerBI_AssetReliabilityKPIs ORDER BY TotalMaintenanceSpendAUD DESC;
SELECT * FROM dbo.vw_PowerBI_MonthlyMaintenanceKPIs ORDER BY YearMonth DESC;

/******  
T-SQL Script: dbo.LaborRatesAndCosts & Schema Integration

Run this script in SSMS or Azure Data Studio to create the master rate card, populate realistic WA mining trade rates (in AUD), and link it to dbo.ResourceAndCost.******/

USE AustralianMiningCMMS;
GO

/* ============================================================================
   1. CREATE MASTER TABLE: LABOR RATES & BURDENED COSTS
============================================================================ */
CREATE TABLE dbo.LaborRatesAndCosts (
    RateID              VARCHAR(20)    NOT NULL PRIMARY KEY,
    TradeCode           VARCHAR(20)    NOT NULL UNIQUE,
    TradeRole           VARCHAR(60)    NOT NULL,
    EmploymentType      VARCHAR(30)    NOT NULL CHECK (EmploymentType IN ('Internal FIFO', 'OEM Contractor', 'Specialist Subcontractor')),
    ShiftType           VARCHAR(25)    NOT NULL CHECK (ShiftType IN ('Day Shift', 'Night Shift', 'Overtime / Callout')),
    BaseHourlyRateAUD   DECIMAL(8, 2)  NOT NULL CHECK (BaseHourlyRateAUD > 0),
    SiteAllowanceAUD    DECIMAL(8, 2)  NOT NULL DEFAULT 0.00, -- Pilbara / Remote Site Allowance
    SuperAndOncostsPct  DECIMAL(5, 2)  NOT NULL DEFAULT 15.00, -- Superannuation (12%+) & Workers Comp burden
    BurdenedRateAUD     AS (CAST((BaseHourlyRateAUD + SiteAllowanceAUD) * (1 + (SuperAndOncostsPct / 100.0)) AS DECIMAL(10, 2))) PERSISTED,
    EffectiveFromDate   DATE           NOT NULL,
    IsActive            BIT            NOT NULL DEFAULT 1
);
GO

/* ============================================================================
   2. POPULATE REALISTIC WA MINING TRADE RATES (AUD)
============================================================================ */
INSERT INTO dbo.LaborRatesAndCosts
    (RateID, TradeCode, TradeRole, EmploymentType, ShiftType, BaseHourlyRateAUD, SiteAllowanceAUD, SuperAndOncostsPct, EffectiveFromDate, IsActive)
VALUES
    ('RT-001', 'HDF-INT-DAY',  'Heavy Duty Diesel Fitter',       'Internal FIFO',            'Day Shift',          105.00, 21.00, 15.00, '2026-07-01', 1),
    ('RT-002', 'HDF-INT-NGT',  'Heavy Duty Diesel Fitter',       'Internal FIFO',            'Night Shift',        105.00, 36.00, 15.00, '2026-07-01', 1),
    ('RT-003', 'FPM-INT-DAY',  'Fixed Plant Mechanical Fitter',  'Internal FIFO',            'Day Shift',          102.00, 20.00, 15.00, '2026-07-01', 1),
    ('RT-004', 'HVE-INT-DAY',  'HV Electrician / Instro',        'Internal FIFO',            'Day Shift',          112.00, 23.00, 15.00, '2026-07-01', 1),
    ('RT-005', 'BMK-INT-DAY',  'Boilermaker / Welder',           'Internal FIFO',            'Day Shift',          103.00, 20.50, 15.00, '2026-07-01', 1),
    ('RT-006', 'CMA-INT-DAY',  'Condition Monitoring Analyst',   'Internal FIFO',            'Day Shift',          98.00,  19.00, 15.00, '2026-07-01', 1),
    ('RT-007', 'OEM-CAT-FLD',  'WesTrac CAT Field Service Tech', 'OEM Contractor',           'Day Shift',          185.00, 25.00, 0.00,  '2026-07-01', 1),
    ('RT-008', 'NDT-SPC-EXT',  'Statutory NDT / Crane Inspector','Specialist Subcontractor', 'Day Shift',          210.00, 30.00, 0.00,  '2026-07-01', 1);
GO

/* ============================================================================
   3. LINK RESOURCE & COST TO LABOR RATES (FOREIGN KEY INTEGRATION)
============================================================================ */

-- Add RateID column to ResourceAndCost
ALTER TABLE dbo.ResourceAndCost
ADD RateID VARCHAR(20) NULL;
GO

-- Backfill existing ResourceAndCost rows to map to the new RateIDs
UPDATE rc
SET rc.RateID = CASE 
    WHEN rc.TradeRole = 'Heavy Duty Diesel Fitter'      THEN 'RT-001'
    WHEN rc.TradeRole = 'Fixed Plant Mechanical Fitter' THEN 'RT-003'
    WHEN rc.TradeRole = 'HV Electrician / Instro'       THEN 'RT-004'
    WHEN rc.TradeRole = 'Condition Monitoring Analyst'  THEN 'RT-006'
    WHEN rc.TradeRole = 'Boilermaker / Welder'          THEN 'RT-005'
    ELSE 'RT-001'
END
FROM dbo.ResourceAndCost rc;
GO

-- Enforce Foreign Key constraint
ALTER TABLE dbo.ResourceAndCost
ADD CONSTRAINT FK_Cost_LaborRate FOREIGN KEY (RateID) REFERENCES dbo.LaborRatesAndCosts(RateID);
GO

/* ============================================================================
   4. VALIDATION QUERY: COMPARE INTERNAL VS. OEM CONTRACTOR SPEND
============================================================================ */
SELECT 
    lr.RateID,
    lr.TradeCode,
    lr.TradeRole,
    lr.EmploymentType,
    lr.ShiftType,
    lr.BaseHourlyRateAUD,
    lr.SiteAllowanceAUD,
    lr.BurdenedRateAUD,
    COUNT(rc.CostEntryID) AS TotalJobsLogged,
    ISNULL(SUM(rc.LaborHours), 0.00) AS TotalHoursWorked,
    ISNULL(SUM(rc.LaborHours * lr.BurdenedRateAUD), 0.00) AS TotalBurdenedLaborCostAUD
FROM dbo.LaborRatesAndCosts lr
LEFT JOIN dbo.ResourceAndCost rc ON lr.RateID = rc.RateID
GROUP BY 
    lr.RateID, lr.TradeCode, lr.TradeRole, lr.EmploymentType, 
    lr.ShiftType, lr.BaseHourlyRateAUD, lr.SiteAllowanceAUD, lr.BurdenedRateAUD
ORDER BY TotalBurdenedLaborCostAUD DESC;
GO


/******
1. Updated Stored Procedure (dbo.usp_GenerateHistoricalCMMSData)

This updated version dynamically queries active rates from dbo.LaborRatesAndCosts (including night shifts and OEM contractors) and inserts RateID and BurdenedRateAUD directly into dbo.ResourceAndCost. ********/

USE AustralianMiningCMMS;
GO

CREATE OR ALTER PROCEDURE dbo.usp_GenerateHistoricalCMMSData
    @NumWorkOrders INT = 1200,
    @MonthsBack    INT = 12
AS
BEGIN
    SET NOCOUNT ON;

    IF OBJECT_ID('dbo.TR_DeductStockOnIssue', 'TR') IS NOT NULL
        DISABLE TRIGGER dbo.TR_DeductStockOnIssue ON dbo.ResourceAndCost;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @i INT = 1;
        DECLARE @MaxWO INT;
        DECLARE @MaxCost INT;

        SELECT @MaxWO = ISNULL(MAX(CAST(SUBSTRING(WorkOrderID, 4, 10) AS INT)), 90000)
        FROM dbo.WorkOrderManagement;

        SELECT @MaxCost = ISNULL(MAX(CAST(SUBSTRING(CostEntryID, 5, 10) AS INT)), 70000)
        FROM dbo.ResourceAndCost;

        -- Maintainable child assets
        DECLARE @MaintainableAssets TABLE (
            RowNum INT IDENTITY(1,1),
            AssetID VARCHAR(20),
            CostCenter VARCHAR(30)
        );

        INSERT INTO @MaintainableAssets (AssetID, CostCenter)
        SELECT 
            AssetID,
            CASE 
                WHEN AssetClass = 'Haul Truck'       THEN 'CC-4100-HME-TRUCKS'
                WHEN AssetClass = 'Mining Excavator' THEN 'CC-4120-HME-DIGGERS'
                WHEN AssetClass IN ('Track Dozer', 'Motor Grader') THEN 'CC-4150-HME-ANCILLARY'
                WHEN AssetClass = 'Gyratory Crusher' THEN 'CC-5100-PROC-CRUSHING'
                WHEN AssetClass = 'Conveyor System'  THEN 'CC-5120-PROC-CONVEYING'
                WHEN AssetClass = 'Vibrating Screen' THEN 'CC-5130-PROC-SCREENING'
                ELSE 'CC-5180-PROC-TAILINGS'
            END
        FROM dbo.AssetRegistry
        WHERE ParentAssetID IN ('AST-1100', 'AST-1200');

        DECLARE @AssetCount INT = (SELECT COUNT(*) FROM @MaintainableAssets);

        -- Spare parts list
        DECLARE @PartsList TABLE (
            RowNum INT IDENTITY(1,1),
            PartID VARCHAR(20),
            UnitCostAUD DECIMAL(12,2)
        );

        INSERT INTO @PartsList (PartID, UnitCostAUD)
        SELECT PartID, UnitCostAUD FROM dbo.InventoryProcurement;

        DECLARE @PartCount INT = (SELECT COUNT(*) FROM @PartsList);

        -- Active Labor Rates from master table
        DECLARE @ActiveRates TABLE (
            RowNum INT IDENTITY(1,1),
            RateID VARCHAR(20),
            TradeRole VARCHAR(60),
            ShiftType VARCHAR(25),
            BurdenedRateAUD DECIMAL(10,2)
        );

        INSERT INTO @ActiveRates (RateID, TradeRole, ShiftType, BurdenedRateAUD)
        SELECT RateID, TradeRole, ShiftType, BurdenedRateAUD
        FROM dbo.LaborRatesAndCosts
        WHERE IsActive = 1;

        DECLARE @RateCount INT = (SELECT COUNT(*) FROM @ActiveRates);

        WHILE @i <= @NumWorkOrders
        BEGIN
            DECLARE @NewWOID VARCHAR(20) = 'WO-' + CAST(@MaxWO + @i AS VARCHAR(10));
            DECLARE @NewCostID VARCHAR(20) = 'CST-' + CAST(@MaxCost + @i AS VARCHAR(10));

            -- Pick random asset
            DECLARE @RandAssetRow INT = ABS(CHECKSUM(NEWID())) % @AssetCount + 1;
            DECLARE @AssetID VARCHAR(20), @CostCenter VARCHAR(30);
            SELECT @AssetID = AssetID, @CostCenter = CostCenter 
            FROM @MaintainableAssets WHERE RowNum = @RandAssetRow;

            -- Pick random spare part
            DECLARE @RandPartRow INT = ABS(CHECKSUM(NEWID())) % @PartCount + 1;
            DECLARE @PartID VARCHAR(20), @UnitPrice DECIMAL(12,2);
            SELECT @PartID = PartID, @UnitPrice = UnitCostAUD 
            FROM @PartsList WHERE RowNum = @RandPartRow;

            -- Pick matching PM schedule
            DECLARE @PMID VARCHAR(20) = NULL;
            SELECT TOP 1 @PMID = PMID 
            FROM dbo.PreventivePredictiveMaintenance 
            WHERE AssetID = @AssetID ORDER BY NEWID();

            -- Work Order Type Distribution (50% PM, 25% CM, 15% BD, 10% PdM)
            DECLARE @TypeRoll INT = ABS(CHECKSUM(NEWID())) % 100;
            DECLARE @WOType VARCHAR(25), @Priority VARCHAR(20), @FailureCode VARCHAR(50), @Desc NVARCHAR(250);

            IF @TypeRoll < 50
            BEGIN
                SET @WOType = 'PM01 - Preventive';
                SET @Priority = '3 - Routine';
                SET @FailureCode = 'N/A - Scheduled';
                SET @Desc = 'Scheduled OEM preventive service, fluid sampling, and safety check';
            END
            ELSE IF @TypeRoll < 75
            BEGIN
                SET @WOType = 'CM02 - Corrective';
                SET @Priority = '2 - Urgent';
                SET @FailureCode = 'FM-WER-01 (Abrasive Wear)';
                SET @Desc = 'Corrective component replacement identified during routine inspection';
                SET @PMID = NULL;
            END
            ELSE IF @TypeRoll < 90
            BEGIN
                SET @WOType = 'BD03 - Breakdown';
                SET @Priority = '1 - Emergency';
                SET @FailureCode = 'FM-HYD-04 (Component Failure)';
                SET @Desc = 'Unplanned operational breakdown requiring immediate field response';
                SET @PMID = NULL;
            END
            ELSE
            BEGIN
                SET @WOType = 'PD04 - Predictive';
                SET @Priority = '4 - Shutdown';
                SET @FailureCode = 'FM-BRG-02 (Vibration Alert)';
                SET @Desc = 'Condition-based intervention triggered by online vibration/oil telemetry';
            END

            DECLARE @DaysAgo INT = ABS(CHECKSUM(NEWID())) % (@MonthsBack * 30);
            DECLARE @CreatedDate DATE = DATEADD(DAY, -@DaysAgo, CAST(GETDATE() AS DATE));
            
            DECLARE @WOStatus VARCHAR(25), @CompletedDate DATE = NULL, @DowntimeHours DECIMAL(6,2);

            IF @DaysAgo > 14
            BEGIN
                SET @WOStatus = 'Completed';
                SET @CompletedDate = DATEADD(DAY, ABS(CHECKSUM(NEWID())) % 4, @CreatedDate);
            END
            ELSE
            BEGIN
                DECLARE @StatRoll INT = ABS(CHECKSUM(NEWID())) % 3;
                SET @WOStatus = CASE @StatRoll WHEN 0 THEN 'In Progress' WHEN 1 THEN 'Scheduled' ELSE 'Awaiting Parts' END;
            END

            SET @DowntimeHours = CASE 
                                    WHEN @WOType = 'BD03 - Breakdown' THEN CAST((ABS(CHECKSUM(NEWID())) % 18 + 3) + 0.5 AS DECIMAL(6,2))
                                    WHEN @WOType = 'PM01 - Preventive' THEN CAST((ABS(CHECKSUM(NEWID())) % 8 + 2) AS DECIMAL(6,2))
                                    ELSE CAST((ABS(CHECKSUM(NEWID())) % 10 + 1) AS DECIMAL(6,2))
                                 END;

            DECLARE @PartsQty INT = CASE WHEN @UnitPrice > 10000 THEN 1 ELSE (ABS(CHECKSUM(NEWID())) % 4 + 1) END;

            INSERT INTO dbo.WorkOrderManagement (
                WorkOrderID, AssetID, PMID, PrimaryPartID, WOType, Priority, WOStatus,
                WorkDescription, ISO_FailureCode, CreatedDate, CompletedDate, DowntimeHours, PartsQtyRequired
            )
            VALUES (
                @NewWOID, @AssetID, @PMID, @PartID, @WOType, @Priority, @WOStatus,
                @Desc, @FailureCode, @CreatedDate, @CompletedDate, @DowntimeHours, @PartsQty
            );

            -- Log Resource & Cost using master LaborRatesAndCosts
            IF @WOStatus IN ('Completed', 'In Progress')
            BEGIN
                DECLARE @RandRateRow INT = ABS(CHECKSUM(NEWID())) % @RateCount + 1;
                DECLARE @RateID VARCHAR(20), @TradeRole VARCHAR(60), @ShiftType VARCHAR(25), @BurdenedRate DECIMAL(10,2);

                SELECT 
                    @RateID = RateID,
                    @TradeRole = TradeRole,
                    @ShiftType = ShiftType,
                    @BurdenedRate = BurdenedRateAUD
                FROM @ActiveRates WHERE RowNum = @RandRateRow;

                DECLARE @TechID VARCHAR(20) = 'TECH-' + CAST(101 + (ABS(CHECKSUM(NEWID())) % 15) AS VARCHAR(5));
                DECLARE @Roster VARCHAR(30) = CASE 
                                                WHEN @ShiftType = 'Night Shift' THEN 'Panel B Night (8:6 FIFO)'
                                                WHEN @RateID IN ('RT-007', 'RT-008') THEN 'Vendor Callout'
                                                ELSE 'Panel A Day (8:6 FIFO)'
                                              END;

                DECLARE @LaborHours DECIMAL(6,2) = CAST((ABS(CHECKSUM(NEWID())) % 14 + 2) + 0.5 AS DECIMAL(6,2));
                DECLARE @QtyUsed INT = CASE WHEN @WOStatus = 'Completed' THEN @PartsQty ELSE 0 END;
                DECLARE @MatCost DECIMAL(12,2) = CAST(@QtyUsed * @UnitPrice AS DECIMAL(12,2));
                DECLARE @PostDate DATE = ISNULL(@CompletedDate, @CreatedDate);

                INSERT INTO dbo.ResourceAndCost (
                    CostEntryID, WorkOrderID, PartID, RateID, TechnicianID, TradeRole, CrewRoster,
                    LaborHours, HourlyRateAUD, PartQtyUsed, MaterialCostAUD, CostCenter, PostingDate
                )
                VALUES (
                    @NewCostID, @NewWOID, CASE WHEN @QtyUsed > 0 THEN @PartID ELSE NULL END, @RateID,
                    @TechID, @TradeRole, @Roster, @LaborHours, @BurdenedRate, @QtyUsed, @MatCost, @CostCenter, @PostDate
                );
            END

            SET @i = @i + 1;
        END

        COMMIT TRANSACTION;
        PRINT 'Successfully generated ' + CAST(@NumWorkOrders AS VARCHAR(10)) + ' historical Work Orders linked to LaborRatesAndCosts.';
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;

    IF OBJECT_ID('dbo.TR_DeductStockOnIssue', 'TR') IS NOT NULL
        ENABLE TRIGGER dbo.TR_DeductStockOnIssue ON dbo.ResourceAndCost;
END;
GO

/***** 
2. Data Custodian Quality & Governance Audit Script

As a Data Custodian in WA mining, running a scheduled governance check catches broken master data, unclosed work orders, and compliance gaps before month-end finance close or WorkSafe Mines Safety audits.*****/

USE AustralianMiningCMMS;
GO

/* ============================================================================
   DATA CUSTODIAN GOVERNANCE & DATA QUALITY AUDIT REPORT
============================================================================ */
SELECT * FROM (
    -- Check 1: Completed Breakdown/Corrective WOs missing valid ISO 14224 Failure Codes
    SELECT 
        '1. Work Order Quality' AS AuditDomain,
        'Missing ISO Failure Mode on Breakdown/Corrective WO' AS CheckDescription,
        COUNT(*) AS ExceptionCount,
        'High - Impacts Reliability / MTBF Analytics' AS Severity
    FROM dbo.WorkOrderManagement
    WHERE WOType IN ('BD03 - Breakdown', 'CM02 - Corrective')
      AND WOStatus = 'Completed'
      AND (ISO_FailureCode IS NULL OR ISO_FailureCode = 'N/A - Scheduled')

    UNION ALL

    -- Check 2: Completed Work Orders with Zero Cost Entries (Financial Leakage)
    SELECT 
        '2. Financial Integrity',
        'Completed Work Orders Missing Labor/Material Cost Postings',
        COUNT(*),
        'Critical - Understates Maintenance Spend'
    FROM dbo.WorkOrderManagement wo
    LEFT JOIN dbo.ResourceAndCost rc ON wo.WorkOrderID = rc.WorkOrderID
    WHERE wo.WOStatus = 'Completed'
      AND rc.CostEntryID IS NULL

    UNION ALL

    -- Check 3: Aging Open Work Orders (> 30 Days Old)
    SELECT 
        '3. Backlog Hygiene',
        'Open Work Orders Aging > 30 Days',
        COUNT(*),
        'Medium - Requires Planner Review'
    FROM dbo.WorkOrderManagement
    WHERE WOStatus IN ('In Progress', 'Scheduled', 'Awaiting Parts')
      AND DATEDIFF(DAY, CreatedDate, CAST(GETDATE() AS DATE)) > 30

    UNION ALL

    -- Check 4: Overdue Statutory WA Mines Safety Inspections
    SELECT 
        '4. Statutory Compliance',
        'Overdue Statutory PM Schedules (WA WHS Mines Regs)',
        COUNT(*),
        'Critical - Regulatory Compliance Breach Risk'
    FROM dbo.PreventivePredictiveMaintenance
    WHERE IsStatutory = 1
      AND NextDueDate < CAST(GETDATE() AS DATE)

    UNION ALL

    -- Check 5: Criticality A Assets with Zero PM/PdM Strategy Assigned
    SELECT 
        '5. Asset Master Data',
        'Criticality A Equipment Without Active PM/PdM Strategy',
        COUNT(*),
        'High - Unmitigated Operational Risk'
    FROM dbo.AssetRegistry ar
    LEFT JOIN dbo.PreventivePredictiveMaintenance pm ON ar.AssetID = pm.AssetID
    WHERE ar.Criticality = 'A - Critical'
      AND ar.ParentAssetID IN ('AST-1100', 'AST-1200')
      AND pm.PMID IS NULL

    UNION ALL

    -- Check 6: Critical Spares at or Below Reorder Point
    SELECT 
        '6. Inventory Control',
        'Warehouse Stock At or Below Reorder Point (ROP)',
        COUNT(*),
        'High - Potential Stockout / Extended Downtime'
    FROM dbo.InventoryProcurement
    WHERE StockOnHand <= ReorderPoint

    UNION ALL

    -- Check 7: Cost Entries Using Inactive or Unmapped Labor Rates
    SELECT 
        '7. Rate Card Governance',
        'Cost Entries Linked to Inactive or Missing RateID',
        COUNT(*),
        'Medium - Rate Governance Audit'
    FROM dbo.ResourceAndCost rc
    LEFT JOIN dbo.LaborRatesAndCosts lr ON rc.RateID = lr.RateID
    WHERE rc.RateID IS NULL OR lr.IsActive = 0
) AuditSummary
ORDER BY 
    CASE Severity 
        WHEN 'Critical - Regulatory Compliance Breach Risk' THEN 1
        WHEN 'Critical - Understates Maintenance Spend' THEN 2
        WHEN 'High - Impacts Reliability / MTBF Analytics' THEN 3
        WHEN 'High - Unmitigated Operational Risk' THEN 4
        WHEN 'High - Potential Stockout / Extended Downtime' THEN 5
        ELSE 6
    END;
GO

/******* Add Work Order Operations********/



/* ============================================================================
   1. CREATE TABLE: WORK ORDER OPERATIONS (MULTI-STEP EXECUTION)
============================================================================ */
CREATE TABLE dbo.WorkOrderOperations (
    OperationID         INT IDENTITY(1,1) PRIMARY KEY,
    WorkOrderID         VARCHAR(20)    NOT NULL,
    OperationNumber     VARCHAR(10)    NOT NULL, -- Standard CMMS step numbering: '0010', '0020', '0030'
    WorkCenter          VARCHAR(40)    NOT NULL, -- e.g., 'HME-MECH', 'HME-ELEC', 'FIXED-PLANT', 'NDT-INSP'
    TradeRole           VARCHAR(60)    NOT NULL,
    RateID              VARCHAR(20)    NULL,     -- Links to LaborRatesAndCosts for planned cost estimation
    OperationDesc       NVARCHAR(200)  NOT NULL,
    OperationStatus     VARCHAR(25)    NOT NULL CHECK (OperationStatus IN ('Completed', 'In Progress', 'Scheduled', 'Skipped')),
    PlannedHours        DECIMAL(6, 2)  NOT NULL CHECK (PlannedHours >= 0),
    ActualHours         DECIMAL(6, 2)  NOT NULL DEFAULT 0.00 CHECK (ActualHours >= 0),
    HourVariance        AS (CAST(ActualHours - PlannedHours AS DECIMAL(6, 2))) PERSISTED,
    StatutorySignOff    BIT            NOT NULL DEFAULT 0, -- 1 = Statutory hold-point verified & signed
    SignedOffBy         VARCHAR(50)    NULL,
    CompletedDateTime   DATETIME2(0)   NULL,     -- Stored in Perth local time (AWST)
    CONSTRAINT FK_WOOp_WO   FOREIGN KEY (WorkOrderID) REFERENCES dbo.WorkOrderManagement(WorkOrderID),
    CONSTRAINT FK_WOOp_Rate FOREIGN KEY (RateID)      REFERENCES dbo.LaborRatesAndCosts(RateID),
    CONSTRAINT UQ_WO_OpNum  UNIQUE (WorkOrderID, OperationNumber)
);
GO

/* ============================================================================
   2. POPULATE REALISTIC MULTI-STEP MINING WORK ORDER OPERATIONS
============================================================================ */
INSERT INTO dbo.WorkOrderOperations 
    (WorkOrderID, OperationNumber, WorkCenter, TradeRole, RateID, OperationDesc, OperationStatus, PlannedHours, ActualHours, StatutorySignOff, SignedOffBy, CompletedDateTime)
VALUES
    -- WO-90001: CAT 793F Haul Truck 500hr Service (Multi-trade sequence)
    ('WO-90001', '0010', 'HME-MECH',    'Heavy Duty Diesel Fitter',      'RT-001', 'Isolate battery & hydraulic accumulators; apply personal danger locks', 'Completed',   0.50, 0.50, 1, 'TECH-101', '2026-11-10 07:30:00'),
    ('WO-90001', '0020', 'HME-MECH',    'Heavy Duty Diesel Fitter',      'RT-001', 'Drain engine oil, replace 4x CAT-1R-1808 filters & take ICP oil sample',  'Completed',   3.50, 4.00, 0, 'TECH-101', '2026-11-10 11:30:00'),
    ('WO-90001', '0030', 'HME-ELEC',    'HV Electrician / Instro',       'RT-004', 'Inspect 24V starting/charging system, VIMS telemetry & emergency stops',  'Completed',   1.50, 1.50, 1, 'TECH-103', '2026-11-10 13:00:00'),
    ('WO-90001', '0040', 'HME-MECH',    'Heavy Duty Diesel Fitter',      'RT-001', 'De-isolate, pressure test hydraulic circuits & sign off return to ops',  'Completed',   1.00, 0.50, 1, 'SUP-HME01','2026-11-10 13:30:00'),

    -- WO-90002: Haul Truck 02 Hydraulic Pump Breakdown (In Progress)
    ('WO-90002', '0010', 'HME-MECH',    'Heavy Duty Diesel Fitter',      'RT-002', 'Tag out truck in Heavy Vehicle Workshop bay 3; depressurize hoist tank', 'Completed',   1.00, 1.50, 1, 'TECH-101', '2026-12-02 20:30:00'),
    ('WO-90002', '0020', 'HME-MECH',    'Heavy Duty Diesel Fitter',      'RT-002', 'Remove failed main hydraulic piston pump & flush suction manifold',     'Completed',   6.00, 7.50, 0, 'TECH-101', '2026-12-03 04:00:00'),
    ('WO-90002', '0030', 'OEM-WESTRAC', 'WesTrac CAT Field Service Tech','RT-007', 'Install replacement CAT-388-9210 pump, set case drain & relief pressures', 'In Progress', 6.00, 5.00, 0, NULL,       NULL),

    -- WO-90003: Primary Gyratory Crusher Liner Changeout (Planned Shutdown)
    ('WO-90003', '0010', 'FIXED-PLANT', 'Fixed Plant Mechanical Fitter', 'RT-003', 'Perform LOTO isolation on crusher main drive & lube oil pumps',           'Scheduled',   1.50, 0.00, 1, NULL,       NULL),
    ('WO-90003', '0020', 'FIXED-PLANT', 'Boilermaker / Welder',          'RT-005', 'Arc-air gouge and remove worn manganese concave liner segments',         'Scheduled',   12.00,0.00, 0, NULL,       NULL),
    ('WO-90003', '0030', 'FIXED-PLANT', 'Fixed Plant Mechanical Fitter', 'RT-003', 'Install new Metso concave liner set & pour epoxy backing compound',      'Scheduled',   10.00,0.00, 0, NULL,       NULL),

    -- WO-90008: Track Dozer 250hr Statutory Inspection
    ('WO-90008', '0010', 'HME-MECH',    'Heavy Duty Diesel Fitter',      'RT-001', 'Statutory ROPS/FOPS structural check & service/park brake holding test', 'Completed',   2.50, 3.00, 1, 'TECH-101', '2026-11-20 10:00:00'),
    ('WO-90008', '0020', 'HME-ELEC',    'HV Electrician / Instro',       'RT-004', 'Statutory AFFF fire suppression actuator & pressure gauge certification','Completed',   2.00, 2.00, 1, 'TECH-103', '2026-11-20 12:00:00');
GO

/* ============================================================================
   3. ANALYTICS QUERY: PLANNED VS. ACTUAL HOURS & STATUTORY SIGN-OFF AUDIT
============================================================================ */
SELECT 
    wo.WorkOrderID,
    ar.AssetName,
    wo.WOStatus AS HeaderStatus,
    COUNT(op.OperationID) AS TotalOperations,
    SUM(CASE WHEN op.OperationStatus = 'Completed' THEN 1 ELSE 0 END) AS CompletedOperations,
    SUM(op.PlannedHours) AS TotalPlannedHours,
    SUM(op.ActualHours) AS TotalActualHours,
    SUM(op.HourVariance) AS NetHourVariance,
    -- Flag WOs where all operations are done, but header is still open ("Ghost Backlog")
    CASE 
        WHEN wo.WOStatus <> 'Completed' 
             AND COUNT(op.OperationID) = SUM(CASE WHEN op.OperationStatus = 'Completed' THEN 1 ELSE 0 END)
        THEN 'ALERT: All Ops Completed - Close Header'
        ELSE 'OK'
    END AS BacklogAuditFlag
FROM dbo.WorkOrderManagement wo
INNER JOIN dbo.AssetRegistry ar ON wo.AssetID = ar.AssetID
INNER JOIN dbo.WorkOrderOperations op ON wo.WorkOrderID = op.WorkOrderID
GROUP BY wo.WorkOrderID, ar.AssetName, wo.WOStatus
ORDER BY wo.WorkOrderID;
GO

/* Add work Order operations to all existing work orders*/


SET NOCOUNT ON;

BEGIN TRY
    BEGIN TRANSACTION;

    INSERT INTO dbo.WorkOrderOperations (
        WorkOrderID,
        OperationNumber,
        WorkCenter,
        TradeRole,
        RateID,
        OperationDesc,
        OperationStatus,
        PlannedHours,
        ActualHours,
        StatutorySignOff,
        SignedOffBy,
        CompletedDateTime
    )
    SELECT 
        wo.WorkOrderID,
        op.OperationNumber,
        -- Route WorkCenter based on Asset Hierarchy (HME vs Fixed Plant)
        CASE 
            WHEN op.OperationNumber = '0030' THEN 'HME-ELEC'
            WHEN ar.ParentAssetID = 'AST-1100' THEN 'HME-MECH'
            ELSE 'FIXED-PLANT'
        END AS WorkCenter,
        -- Assign TradeRole
        CASE 
            WHEN op.OperationNumber = '0030' THEN 'HV Electrician / Instro'
            WHEN ar.ParentAssetID = 'AST-1100' THEN 'Heavy Duty Diesel Fitter'
            ELSE 'Fixed Plant Mechanical Fitter'
        END AS TradeRole,
        -- Map to active RateID in LaborRatesAndCosts
        CASE 
            WHEN op.OperationNumber = '0030' THEN 'RT-004'
            WHEN ar.ParentAssetID = 'AST-1100' THEN 'RT-001'
            ELSE 'RT-003'
        END AS RateID,
        op.OperationDesc,
        -- Align OperationStatus with parent WorkOrder Status
        CASE 
            WHEN wo.WOStatus = 'Completed' THEN 'Completed'
            WHEN wo.WOStatus = 'In Progress' AND op.OperationNumber = '0010' THEN 'Completed'
            WHEN wo.WOStatus = 'In Progress' AND op.OperationNumber = '0020' THEN 'In Progress'
            ELSE 'Scheduled'
        END AS OperationStatus,
        op.PlannedHours,
        -- Calculate ActualHours only for Completed or In Progress steps
        CASE 
            WHEN wo.WOStatus = 'Completed' THEN 
                CAST(op.PlannedHours + ((ABS(CHECKSUM(NEWID())) % 3 - 1) * 0.50) AS DECIMAL(6,2))
            WHEN wo.WOStatus = 'In Progress' AND op.OperationNumber = '0010' THEN op.PlannedHours
            WHEN wo.WOStatus = 'In Progress' AND op.OperationNumber = '0020' THEN CAST(op.PlannedHours * 0.50 AS DECIMAL(6,2))
            ELSE 0.00
        END AS ActualHours,
        op.StatutorySignOff,
        -- Populate SignedOffBy for completed operations
        CASE 
            WHEN wo.WOStatus = 'Completed' OR (wo.WOStatus = 'In Progress' AND op.OperationNumber = '0010')
            THEN 'TECH-' + CAST(101 + (ABS(CHECKSUM(NEWID())) % 5) AS VARCHAR(5))
            ELSE NULL
        END AS SignedOffBy,
        -- Populate AWST Completion Timestamp
        CASE 
            WHEN wo.WOStatus = 'Completed' 
            THEN DATEADD(HOUR, op.HourOffset, CAST(ISNULL(wo.CompletedDate, wo.CreatedDate) AS DATETIME2(0)))
            WHEN wo.WOStatus = 'In Progress' AND op.OperationNumber = '0010'
            THEN DATEADD(HOUR, 8, CAST(wo.CreatedDate AS DATETIME2(0)))
            ELSE NULL
        END AS CompletedDateTime
    FROM dbo.WorkOrderManagement wo
    INNER JOIN dbo.AssetRegistry ar 
        ON wo.AssetID = ar.AssetID
    -- Define the 3 standard mining maintenance steps per Work Order
    CROSS APPLY (
        VALUES 
            ('0010', 'Isolate energy sources, apply LOTO danger tags & complete JHA safety check', 1.00, 1, 8),
            ('0020', 'Execute primary mechanical repair, component swap, or OEM service task',        4.50, 0, 13),
            ('0030', 'Electrical/sensor verification, functional test, de-isolate & sign-off',       1.50, 1, 15)
    ) AS op(OperationNumber, OperationDesc, PlannedHours, StatutorySignOff, HourOffset)
    -- Only insert for Work Orders that do not already have operations
    WHERE NOT EXISTS (
        SELECT 1 
        FROM dbo.WorkOrderOperations existing 
        WHERE existing.WorkOrderID = wo.WorkOrderID
    );

    DECLARE @InsertedRows INT = @@ROWCOUNT;
    COMMIT TRANSACTION;

    PRINT 'Successfully generated ' + CAST(@InsertedRows AS VARCHAR(10)) + ' operations across all missing Work Orders.';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

/* ============================================================================
   VERIFICATION QUERY: CONFIRM 100% WORK ORDER COVERAGE
============================================================================ */
SELECT 
    COUNT(DISTINCT wo.WorkOrderID) AS TotalWorkOrders,
    COUNT(DISTINCT op.WorkOrderID) AS WorkOrdersWithOperations,
    COUNT(op.OperationID) AS TotalOperationRows,
    SUM(op.PlannedHours) AS TotalPlannedHours,
    SUM(op.ActualHours) AS TotalActualHours,
    SUM(op.HourVariance) AS TotalHourVariance
FROM dbo.WorkOrderManagement wo
LEFT JOIN dbo.WorkOrderOperations op 
    ON wo.WorkOrderID = op.WorkOrderID;
GO

