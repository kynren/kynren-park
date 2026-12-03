-- Places inside a park section (e.g. the outlets of Fruma): one section pin on the map, the places listed under it.
ALTER TABLE "Attraction" ADD COLUMN "insidePoiId" TEXT;
ALTER TABLE "Restaurant" ADD COLUMN "insidePoiId" TEXT;
ALTER TABLE "Shop" ADD COLUMN "insidePoiId" TEXT;
ALTER TABLE "Attraction" ADD CONSTRAINT "Attraction_insidePoiId_fkey" FOREIGN KEY ("insidePoiId") REFERENCES "PointOfInterest"("id") ON DELETE SET NULL ON UPDATE CASCADE;
ALTER TABLE "Restaurant" ADD CONSTRAINT "Restaurant_insidePoiId_fkey" FOREIGN KEY ("insidePoiId") REFERENCES "PointOfInterest"("id") ON DELETE SET NULL ON UPDATE CASCADE;
ALTER TABLE "Shop" ADD CONSTRAINT "Shop_insidePoiId_fkey" FOREIGN KEY ("insidePoiId") REFERENCES "PointOfInterest"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- The built-in pin type for a section (staff can still rename, recolour or hide it).
INSERT INTO "FacilityCategory" ("key", "label", "emoji", "color", "sortOrder", "visible", "builtIn", "updatedAt")
VALUES ('AREA', 'Park section', '🏡', '#2e7d5b', 10, true, true, CURRENT_TIMESTAMP)
ON CONFLICT ("key") DO NOTHING;
