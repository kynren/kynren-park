-- A date with its own programme, used instead of the weekly one.
CREATE TABLE "SpecialDay" (
    "date" DATE NOT NULL,
    "label" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "SpecialDay_pkey" PRIMARY KEY ("date")
);

CREATE TABLE "DaySlot" (
    "id" TEXT NOT NULL,
    "date" DATE NOT NULL,
    "attractionId" TEXT NOT NULL,
    "start" TEXT NOT NULL,
    "end" TEXT NOT NULL,
    "status" "SessionStatus" NOT NULL DEFAULT 'SCHEDULED',
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "DaySlot_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "DaySlot_date_attractionId_start_key" ON "DaySlot"("date", "attractionId", "start");
CREATE INDEX "DaySlot_attractionId_idx" ON "DaySlot"("attractionId");

ALTER TABLE "DaySlot" ADD CONSTRAINT "DaySlot_date_fkey" FOREIGN KEY ("date") REFERENCES "SpecialDay"("date") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DaySlot" ADD CONSTRAINT "DaySlot_attractionId_fkey" FOREIGN KEY ("attractionId") REFERENCES "Attraction"("id") ON DELETE CASCADE ON UPDATE CASCADE;
