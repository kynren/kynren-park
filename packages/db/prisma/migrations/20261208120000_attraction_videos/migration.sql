-- Videos to showcase on a show's page.
ALTER TABLE "Attraction" ADD COLUMN "videos" JSONB NOT NULL DEFAULT '[]';
