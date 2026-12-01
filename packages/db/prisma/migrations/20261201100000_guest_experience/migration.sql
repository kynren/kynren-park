-- AlterTable
ALTER TABLE "Attraction" ADD COLUMN     "covered" BOOLEAN NOT NULL DEFAULT false,
ADD COLUMN     "loudMoments" TEXT,
ADD COLUMN     "sensoryLevel" TEXT;

-- AlterTable
ALTER TABLE "ShowSession" ADD COLUMN     "crowd" TEXT,
ADD COLUMN     "crowdAt" TIMESTAMP(3);

-- AlterTable
ALTER TABLE "ItineraryItem" ADD COLUMN     "homeSentAt" TIMESTAMP(3);

-- CreateTable
CREATE TABLE "PassportStamp" (
    "id" TEXT NOT NULL,
    "code" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "clue" TEXT,
    "emoji" TEXT NOT NULL DEFAULT '⭐',
    "poiId" TEXT,
    "sortOrder" INTEGER NOT NULL DEFAULT 0,
    "active" BOOLEAN NOT NULL DEFAULT true,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "PassportStamp_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "GroupPlan" (
    "id" TEXT NOT NULL,
    "code" TEXT NOT NULL,
    "name" TEXT,
    "date" TEXT NOT NULL,
    "sessionIds" TEXT[] DEFAULT ARRAY[]::TEXT[],
    "meetLat" DOUBLE PRECISION,
    "meetLng" DOUBLE PRECISION,
    "meetNote" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "GroupPlan_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "Rating" (
    "id" TEXT NOT NULL,
    "kind" TEXT NOT NULL,
    "targetId" TEXT NOT NULL DEFAULT '',
    "date" TEXT NOT NULL,
    "deviceKey" TEXT NOT NULL,
    "stars" INTEGER NOT NULL,
    "comment" TEXT,
    "recommend" BOOLEAN,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "Rating_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "PassportStamp_code_key" ON "PassportStamp"("code");

-- CreateIndex
CREATE UNIQUE INDEX "GroupPlan_code_key" ON "GroupPlan"("code");

-- CreateIndex
CREATE INDEX "GroupPlan_date_idx" ON "GroupPlan"("date");

-- CreateIndex
CREATE INDEX "Rating_kind_targetId_idx" ON "Rating"("kind", "targetId");

-- CreateIndex
CREATE INDEX "Rating_date_idx" ON "Rating"("date");

-- CreateIndex
CREATE UNIQUE INDEX "Rating_deviceKey_kind_targetId_date_key" ON "Rating"("deviceKey", "kind", "targetId", "date");


-- A built-in facility category for the sensory map: calm places to take a break. Built in, so the app can find these
-- places by name (staff can still rename, recolour or hide it).
INSERT INTO "FacilityCategory" ("key", "label", "emoji", "color", "sortOrder", "visible", "builtIn", "updatedAt")
VALUES ('QUIET_SPACE', 'Quiet space', '🤫', '#6d5df6', 9, true, true, CURRENT_TIMESTAMP)
ON CONFLICT ("key") DO NOTHING;
