-- Shows that can overlap with any other show (the planner and "My day" do not treat them as a clash).
ALTER TABLE "Attraction" ADD COLUMN "canOverlap" BOOLEAN NOT NULL DEFAULT false;
