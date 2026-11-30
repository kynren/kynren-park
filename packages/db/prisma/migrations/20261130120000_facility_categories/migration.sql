-- Facility categories become data an admin can edit and add to.
-- The pin type column is converted IN PLACE from the PoiType enum to text, so every existing pin keeps its type
-- (Prisma's own diff would drop and re-add the column, losing them).

ALTER TABLE "PointOfInterest" ALTER COLUMN "type" TYPE TEXT USING ("type"::text);

DROP TYPE "PoiType";

CREATE TABLE "FacilityCategory" (
    "key" TEXT NOT NULL,
    "label" TEXT NOT NULL,
    "emoji" TEXT NOT NULL DEFAULT '📍',
    "color" TEXT NOT NULL DEFAULT '#6b7690',
    "sortOrder" INTEGER NOT NULL DEFAULT 0,
    "visible" BOOLEAN NOT NULL DEFAULT true,
    "builtIn" BOOLEAN NOT NULL DEFAULT false,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "FacilityCategory_pkey" PRIMARY KEY ("key")
);

-- The categories the app has always had, with the same labels, symbols and colours.
INSERT INTO "FacilityCategory" ("key", "label", "emoji", "color", "sortOrder", "builtIn") VALUES
  ('RESTROOM',      'Toilets',       '🚻', '#3a86c8', 0, true),
  ('FIRST_AID',     'First aid',     '⛑️', '#e5544b', 1, true),
  ('SHOP',          'Shops',         '🛍️', '#8b6ff0', 2, true),
  ('PARKING',       'Parking',       '🅿️', '#6b6460', 3, true),
  ('ACCESSIBILITY', 'Accessibility', '♿', '#3a86c8', 4, true),
  ('BABY_CHANGING', 'Baby changing', '🍼', '#e2a53b', 5, true),
  ('PICNIC',        'Picnic area',   '🧺', '#2e8b57', 6, true),
  ('ENTRANCE',      'Entrance',      '🚪', '#22b365', 7, true),
  ('INFO',          'Information',   'ℹ️', '#6d5df6', 8, true);
