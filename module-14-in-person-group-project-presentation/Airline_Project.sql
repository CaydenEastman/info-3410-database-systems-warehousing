-- SQL Server / T-SQL. Run all batches in a new, empty project database.
-- This script uses two schemas in the same database for a transactional refresh.
IF DB_NAME() IN ('master','tempdb','model','msdb')
BEGIN
    PRINT 'Select an empty user project database first.';
    SET NOEXEC ON;
END;
IF SCHEMA_ID('ops') IS NOT NULL OR SCHEMA_ID('dw') IS NOT NULL
BEGIN
    PRINT 'Use a fresh database for the installation script.';
    SET NOEXEC ON;
END;
GO
CREATE SCHEMA ops;
GO
CREATE SCHEMA dw;
GO

-- 1. TRANSACTIONAL DDL
CREATE TABLE ops.Customer (
    CustomerID int PRIMARY KEY,
    FirstName varchar(40) NOT NULL, LastName varchar(40) NOT NULL,
    PhoneNumber varchar(25), FrequentFlyerNumber varchar(20),
    Email varchar(120) NOT NULL UNIQUE
);
CREATE TABLE ops.Airport (
    AirportID int PRIMARY KEY,
    AirportCode char(3) NOT NULL UNIQUE,
    Name varchar(100) NOT NULL, City varchar(50) NOT NULL
);
CREATE TABLE ops.FareClass (
    FareClassID int PRIMARY KEY,
    FareClass varchar(30) NOT NULL UNIQUE
);
CREATE TABLE ops.PaymentMethod (
    PaymentMethodID int PRIMARY KEY,
    PaymentMethod varchar(30) NOT NULL UNIQUE
);
CREATE TABLE ops.Booking (
    BookingID int PRIMARY KEY,
    CustomerID int NOT NULL REFERENCES ops.Customer(CustomerID),
    BookingDate date NOT NULL,
    Status varchar(12) NOT NULL CHECK (Status IN ('Confirmed','Pending','Canceled'))
);
CREATE TABLE ops.Flight (
    FlightID int PRIMARY KEY,
    OriginAirportID int NOT NULL REFERENCES ops.Airport(AirportID),
    DestinationAirportID int NOT NULL REFERENCES ops.Airport(AirportID),
    FlightNumber varchar(10) NOT NULL,
    DepartureDateTime datetime2(0) NOT NULL,
    AircraftCapacity smallint NOT NULL CHECK (AircraftCapacity > 0),
    CHECK (OriginAirportID <> DestinationAirportID),
    UNIQUE (FlightNumber, DepartureDateTime)
);
CREATE TABLE ops.Ticket (
    TicketID int PRIMARY KEY,
    BookingID int NOT NULL REFERENCES ops.Booking(BookingID),
    FlightID int NOT NULL REFERENCES ops.Flight(FlightID),
    FareClassID int NOT NULL REFERENCES ops.FareClass(FareClassID),
    SeatNumber varchar(5) NOT NULL,
    Price decimal(12,2) NOT NULL CHECK (Price >= 0),
    UNIQUE (FlightID, SeatNumber)
);
CREATE TABLE ops.Payment (
    PaymentID int PRIMARY KEY,
    BookingID int NOT NULL REFERENCES ops.Booking(BookingID),
    PaymentMethodID int NOT NULL REFERENCES ops.PaymentMethod(PaymentMethodID),
    Amount decimal(12,2) NOT NULL CHECK (Amount > 0),
    PaymentDate date NOT NULL
);

-- 2. WAREHOUSE DDL
-- Entity dimension keys reuse stable operational IDs in this single-source model.
CREATE TABLE dw.DimCustomer (
    CustomerKey int PRIMARY KEY, CustomerID int NOT NULL UNIQUE,
    FirstName varchar(40) NOT NULL, LastName varchar(40) NOT NULL,
    PhoneNumber varchar(25), FrequentFlyerNumber varchar(20),
    Email varchar(120) NOT NULL
);
CREATE TABLE dw.DimAirport (
    AirportKey int PRIMARY KEY, AirportID int NOT NULL UNIQUE,
    AirportCode char(3) NOT NULL, Name varchar(100) NOT NULL,
    City varchar(50) NOT NULL
);
CREATE TABLE dw.DimFareClass (
    FareClassKey int PRIMARY KEY, FareClass varchar(30) NOT NULL UNIQUE
);
CREATE TABLE dw.DimBooking (
    BookingKey int PRIMARY KEY, BookingID int NOT NULL UNIQUE,
    Status varchar(12) NOT NULL
);
CREATE TABLE dw.DimFlight (
    FlightKey int PRIMARY KEY, FlightID int NOT NULL UNIQUE,
    FlightNumber varchar(10) NOT NULL, DepartureDateTime datetime2(0) NOT NULL,
    AircraftCapacity smallint NOT NULL
);
CREATE TABLE dw.DimDate (
    DateKey int PRIMARY KEY, FullDate date NOT NULL UNIQUE,
    DayOfWeek tinyint NOT NULL, [Month] tinyint NOT NULL,
    [Quarter] tinyint NOT NULL, [Year] smallint NOT NULL
);
CREATE TABLE dw.FactTicketSales (
    TicketID int PRIMARY KEY,
    CustomerKey int NOT NULL REFERENCES dw.DimCustomer(CustomerKey),
    FlightKey int NOT NULL REFERENCES dw.DimFlight(FlightKey),
    OriginAirportKey int NOT NULL REFERENCES dw.DimAirport(AirportKey),
    DestAirportKey int NOT NULL REFERENCES dw.DimAirport(AirportKey),
    BookingDateKey int NOT NULL REFERENCES dw.DimDate(DateKey),
    FareClassKey int NOT NULL REFERENCES dw.DimFareClass(FareClassKey),
    BookingKey int NOT NULL REFERENCES dw.DimBooking(BookingKey),
    Price decimal(12,2) NOT NULL CHECK (Price >= 0),
    SeatSold tinyint NOT NULL CHECK (SeatSold IN (0,1))
);
CREATE TABLE dw.AggMonthlyRouteSales (
    BookingMonth date NOT NULL CHECK (DAY(BookingMonth) = 1),
    OriginAirportKey int NOT NULL REFERENCES dw.DimAirport(AirportKey),
    DestAirportKey int NOT NULL REFERENCES dw.DimAirport(AirportKey),
    TicketsSold bigint NOT NULL,
    GrossTicketSales decimal(38,2) NOT NULL,
    PRIMARY KEY (BookingMonth, OriginAirportKey, DestAirportKey)
);
GO

-- 3. SYNTHETIC OPERATIONAL DATA
INSERT ops.Customer VALUES
    (1,'Alex','Rivera',NULL,'FF1001','alex@example.com'),
    (2,'Jordan','Lee',NULL,NULL,'jordan@example.com'),
    (3,'Morgan','Patel',NULL,'FF1003','morgan@example.com'),
    (4,'Taylor','Kim',NULL,NULL,'taylor@example.com');
INSERT ops.Airport VALUES
    (1,'SLC','Salt Lake City International','Salt Lake City'),
    (2,'DEN','Denver International','Denver'),
    (3,'IAH','George Bush Intercontinental','Houston');
INSERT ops.FareClass VALUES (1,'Economy'),(2,'Business');
INSERT ops.PaymentMethod VALUES (1,'Credit Card'),(2,'Travel Credit');
INSERT ops.Booking VALUES
    (101,1,'20261005','Confirmed'), (102,2,'20261011','Confirmed'),
    (103,3,'20261012','Canceled'),  (104,4,'20261101','Pending'),
    (105,1,'20261107','Confirmed'), (106,2,'20261108','Confirmed');
INSERT ops.Flight VALUES
    (201,1,2,'WA101','2026-11-15T08:00:00',150),
    (202,1,3,'WA202','2026-11-16T09:30:00',180),
    (203,2,1,'WA103','2026-12-02T17:00:00',150),
    (204,1,2,'WA101','2026-12-03T08:00:00',150);
INSERT ops.Ticket VALUES
    (1001,101,201,1,'12A',120.00), (1002,101,201,1,'12B',120.00),
    (1003,102,202,2,'02A',420.00), (1004,103,201,1,'15A',135.00),
    (1005,104,202,1,'18C',165.00), (1006,105,203,1,'09A',145.00),
    (1007,106,204,1,'11B',155.00);
INSERT ops.Payment VALUES
    (301,101,1,200.00,'20261005'), (302,101,2,40.00,'20261005'),
    (303,102,1,420.00,'20261011'), (304,105,1,145.00,'20261107'),
    (305,106,1,155.00,'20261108');
GO

-- 4. SNAPSHOT PROGRAMMING
CREATE FUNCTION dw.DateKey (@FullDate date)
RETURNS int
WITH SCHEMABINDING
AS
BEGIN
    RETURN YEAR(@FullDate) * 10000 + MONTH(@FullDate) * 100 + DAY(@FullDate);
END;
GO
-- The bulk fact load fires this trigger. It rebuilds the aggregate once per
-- statement, which is appropriate for this small, full-refresh warehouse.
CREATE TRIGGER dw.trg_FactTicketSales_RefreshAggregate
ON dw.FactTicketSales
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted)
       AND NOT EXISTS (SELECT 1 FROM deleted)
        RETURN;

    DELETE FROM dw.AggMonthlyRouteSales;
    INSERT dw.AggMonthlyRouteSales
        (BookingMonth, OriginAirportKey, DestAirportKey, TicketsSold, GrossTicketSales)
    SELECT DATEFROMPARTS(d.[Year], d.[Month], 1),
           f.OriginAirportKey, f.DestAirportKey,
           SUM(CONVERT(bigint, f.SeatSold)), SUM(f.Price)
    FROM dw.FactTicketSales AS f
    JOIN dw.DimDate AS d ON d.DateKey = f.BookingDateKey
    WHERE f.SeatSold = 1
    GROUP BY d.[Year], d.[Month], f.OriginAirportKey, f.DestAirportKey;
END;
GO
CREATE PROCEDURE dw.RefreshTicketSalesSnapshot
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @LockResult int;
        EXEC @LockResult = sys.sp_getapplock
            @Resource = 'dw.RefreshTicketSalesSnapshot',
            @LockMode = 'Exclusive', @LockOwner = 'Transaction',
            @LockTimeout = 10000;
        IF @LockResult < 0
            THROW 50002, 'Unable to acquire the warehouse refresh lock.', 1;

        DELETE FROM dw.FactTicketSales;
        DELETE FROM dw.AggMonthlyRouteSales;
        DELETE FROM dw.DimCustomer;
        DELETE FROM dw.DimAirport;
        DELETE FROM dw.DimFareClass;
        DELETE FROM dw.DimBooking;
        DELETE FROM dw.DimFlight;
        DELETE FROM dw.DimDate;

        INSERT dw.DimCustomer
        SELECT CustomerID, CustomerID, FirstName, LastName,
               PhoneNumber, FrequentFlyerNumber, Email
        FROM ops.Customer;
        INSERT dw.DimAirport
        SELECT AirportID, AirportID, AirportCode, Name, City FROM ops.Airport;
        INSERT dw.DimFareClass
        SELECT FareClassID, FareClass FROM ops.FareClass;
        INSERT dw.DimBooking
        SELECT BookingID, BookingID, Status FROM ops.Booking;
        INSERT dw.DimFlight
        SELECT FlightID, FlightID, FlightNumber, DepartureDateTime, AircraftCapacity
        FROM ops.Flight;
        -- Monday = 1, independent of the session DATEFIRST setting.
        INSERT dw.DimDate
        SELECT dw.DateKey(b.BookingDate), b.BookingDate,
               1 + ((DATEDIFF(day, '19000101', b.BookingDate) % 7 + 7) % 7),
               MONTH(b.BookingDate), DATEPART(quarter, b.BookingDate),
               YEAR(b.BookingDate)
        FROM (SELECT DISTINCT BookingDate FROM ops.Booking) AS b;

        INSERT dw.FactTicketSales
            (TicketID, CustomerKey, FlightKey, OriginAirportKey, DestAirportKey,
             BookingDateKey, FareClassKey, BookingKey, Price, SeatSold)
        SELECT t.TicketID, b.CustomerID, t.FlightID, f.OriginAirportID,
               f.DestinationAirportID, dw.DateKey(b.BookingDate), t.FareClassID,
               b.BookingID, t.Price, CASE WHEN b.Status = 'Confirmed' THEN 1 ELSE 0 END
        FROM ops.Ticket AS t
        JOIN ops.Booking AS b ON b.BookingID = t.BookingID
        JOIN ops.Flight AS f ON f.FlightID = t.FlightID;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

-- 5. VERIFICATION
-- Run the second refresh to check that repeated runs do not duplicate data.
EXEC dw.RefreshTicketSalesSnapshot;
EXEC dw.RefreshTicketSalesSnapshot;
IF (SELECT COUNT(*) FROM dw.FactTicketSales) <> 7
    THROW 50003, 'Expected seven ticket facts.', 1;
IF (SELECT COUNT(*) FROM dw.AggMonthlyRouteSales) <> 4
   OR (SELECT SUM(TicketsSold) FROM dw.AggMonthlyRouteSales) <> 5
   OR (SELECT SUM(GrossTicketSales) FROM dw.AggMonthlyRouteSales) <> 960.00
    THROW 50004, 'Monthly route totals differ from the seed data.', 1;

SELECT a.BookingMonth, o.AirportCode AS Origin, d.AirportCode AS Destination,
       a.TicketsSold, a.GrossTicketSales
FROM dw.AggMonthlyRouteSales AS a
JOIN dw.DimAirport AS o ON o.AirportKey = a.OriginAirportKey
JOIN dw.DimAirport AS d ON d.AirportKey = a.DestAirportKey
ORDER BY a.BookingMonth, Origin, Destination;
GO
SET NOEXEC OFF;
GO
