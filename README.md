# New-Applications
# Australian Mining CMMS Database Architecture (`AustralianMiningCMMS`)

A relational Computerized Maintenance Management System (CMMS) data model and synthetic dataset generator built for Western Australian mining operations (Pilbara / Goldfields context). 

Designed from a **Maintenance Data Custodian** perspective, this repository provides both a **MS-SQL Server (T-SQL)** enterprise schema and a **Python** SQLite/CSV generator covering all core maintenance modules, statutory compliance tracking, and Power BI analytics views.

---

## 📋 Table of Contents
- [System Overview & Modules](#system-overview--modules)
- [Entity-Relationship Architecture](#entity-relationship-architecture)
- [Australian Mining Domain Standards](#australian-mining-domain-standards)
- [Repository Structure](#repository-structure)
- [Quick Start Guide](#quick-start-guide)
- [Analytics, Triggers & Governance](#analytics-triggers--governance)

---

## 🏗️ System Overview & Modules

The database models six interconnected maintenance modules with strict Primary Key (`PK`) and Foreign Key (`FK`) referential integrity:

1. **Asset Registry (`dbo.AssetRegistry`)**
   - Hierarchical Functional Location (`FLOC`) structure rolling up from individual equipment (CAT 793F Haul Trucks, Komatsu PC5500 Excavators, Metso Gyratory Crushers) to Fleets, Processing Plants, and Mine Sites.
   - Tracks asset criticality (`A`, `B`, `C`), operational status, engine/operating hours, and WA statutory plant registration numbers.

2. **Inventory & Procurement (`dbo.InventoryProcurement`)**
   - Warehouse spare parts catalog with bin locations, `StockOnHand`, `ReorderPoint` (`ROP`), lead times, AUD unit costs, and WA mining OEMs (WesTrac WA, Komatsu Australia, Metso Outotec, Weir Minerals, Pirtek Pilbara).

3. **Preventive & Predictive Maintenance (`dbo.PreventivePredictiveMaintenance`)**
   - Supports both **Time/Meter-based PMs** (e.g., `250hr` / `500hr` OEM services) and **Condition-based Predictive Maintenance (`PdM`)** (e.g., ICP oil wear particle thresholds, vibration RMS velocity limits, ultrasonic liner scans).

4. **Work Order Management (`dbo.WorkOrderManagement`)**
   - Central transactional hub linking assets, PM schedules, and spare parts across Preventive (`PM01`), Corrective (`CM02`), Breakdown (`BD03`), and Predictive (`PD04`) workflows.

5. **Work Order Material Line Items (`dbo.WorkOrderMaterials`)**
   - Many-to-many bridge table enabling a single work order to consume multiple distinct spare parts while capturing historical issue costs.

6. **Labor Rates & Resource Costing (`dbo.LaborRatesAndCosts` & `dbo.ResourceAndCost`)**
   - Master trade rate card separating Internal FIFO crews (8:6 Day/Night rosters) from OEM Contractors, automatically calculating **Burdened AUD Rates** (base rate + remote Pilbara site allowance + superannuation/workers' comp on-costs).

---

## 🔗 Entity-Relationship Architecture

```text
+-----------------------+       +-----------------------------------+

|     AssetRegistry     |       |  PreventivePredictiveMaintenance  |
|-----------------------|       |-----------------------------------|
| PK AssetID            |<------| FK AssetID                        |
| FK ParentAssetID (Self)|      | PK PMID                           |
+-----------------------+       +-----------------------------------+
            ^                                     ^

            |                                     |
            |       +-----------------------+     |
            +-------|  WorkOrderManagement  |-----+

                    |-----------------------|
            +-------| PK WorkOrderID        |-------+

            |       | FK PrimaryPartID      |       |
            |       +-----------------------+       |
            |                   ^                   |
            v                   |                   v
+-----------------------+       |       +-----------------------+

|  WorkOrderMaterials   |       |       |    ResourceAndCost    |
|-----------------------|       |       |-----------------------|
| PK MaterialLineID     |       |       | PK CostEntryID        |
| FK WorkOrderID        |-------+       | FK WorkOrderID        |
| FK PartID             |---+   |       | FK PartID             |
+-----------------------+   |   |       | FK RateID             |---+

                            |   |       +-----------------------+   |
                            v   |                                   v
                +-----------------------+               +-----------------------+

                | InventoryProcurement  |               |  LaborRatesAndCosts   |
                |-----------------------|               |-----------------------|
                | PK PartID             |               | PK RateID             |
                +-----------------------+               +-----------------------+
```

---

## 🇦🇺 Australian Mining Domain Standards

* **ISO 14224 Alignment:** Standardized equipment classes, parent-child functional locations (`WA-PIL-MINE01-HME-TRK01`), and failure mode codes (`FM-HYD-04`, `FM-WER-01`, `FM-BRG-02`).
* **WA WHS (Mines) Regulations Compliance:** Includes `DEMIRS_PlantRegNo` for classified plant registration and `IsStatutory` flags for mandatory statutory inspections (e.g., 250hr fire suppression & brake testing, NDT boom crack inspections).
* **Financial Precision (AUD):** Uses `PERSISTED` computed columns in MS-SQL Server for `BurdenedRateAUD`, `LaborCostAUD`, `ExtendedCostAUD`, and `TotalCostAUD` to prevent rounding discrepancies across ERP/BI reporting.

---

## 📂 Repository Structure

```text
├── sql/
│   ├── 01_create_cmms_schema_and_seed.sql     # Core database creation, constraints & initial seed data
│   ├── 02_hierarchy_triggers_and_views.sql    # Recursive CTEs, stock deduction triggers & compliance views
│   ├── 03_multipart_and_powerbi_views.sql     # WorkOrderMaterials bridge table & MTBF/MTTR/PM KPI views
│   ├── 04_labor_rates_and_costs.sql           # Master trade rate card & burdened AUD cost integration
│   ├── 05_sp_generate_historical_data.sql     # Stored procedure for bulk historical backfill (1,200+ WOs)
│   └── 06_data_custodian_quality_audit.sql    # 7-point data governance & anomaly detection audit script
├── python/
│   └── generate_mining_cmms.py                # Standalone SQLite + CSV dataset generator (no external deps)
└── README.md
```

---

## 🚀 Quick Start Guide

### Option A: Microsoft SQL Server (SSMS / Azure Data Studio)
1. Execute `01_create_cmms_schema_and_seed.sql` to create the `AustralianMiningCMMS` database and populate base master data.
2. Run `02` through `04` in sequence to add triggers, multi-part line items, burdened labor rates, and Power BI views.
3. Generate 12 months of historical maintenance transactions (1,200+ work orders) by running:
   ```sql
   EXEC dbo.usp_GenerateHistoricalCMMSData @NumWorkOrders = 1200, @MonthsBack = 12;
   ```

### Option B: Python (Local SQLite & CSV Export)
1. Ensure Python 3.8+ is installed (uses standard library modules `sqlite3`, `csv`, `random`, `datetime` only).
2. Run the generator script:
   ```bash
   python python/generate_mining_cmms.py
   ```
3. Retrieve the generated SQLite database (`australian_mining_cmms.db`) and individual module `.csv` files from the `./mining_cmms_data/` output directory.

---

## 📊 Analytics, Triggers & Governance

* **Automated Inventory Control:** `TR_DeductStockOnIssue` and `TR_DeductMultiPartStock` validate warehouse `StockOnHand` before issuing parts and block transactions if stock is insufficient.
* **Power BI Ready Views:**
  * `dbo.vw_PowerBI_AssetReliabilityKPIs`: Pre-calculates **MTBF** (Mean Time Between Failures), **MTTR** (Mean Time To Repair), breakdown counts, and total AUD spend per asset.
  * `dbo.vw_PowerBI_MonthlyMaintenanceKPIs`: Tracks **PM Compliance %** and Proactive vs. Reactive work order ratios.
* **Data Quality Governance:** `06_data_custodian_quality_audit.sql` audits missing ISO failure codes, completed work orders with zero cost postings, overdue statutory inspections, and stockout risks.
