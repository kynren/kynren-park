-- CreateTable
CREATE TABLE "ContentSnapshot" (
    "id" TEXT NOT NULL,
    "kind" TEXT NOT NULL,
    "label" TEXT,
    "createdBy" TEXT,
    "hash" TEXT NOT NULL,
    "size" INTEGER NOT NULL,
    "counts" JSONB NOT NULL,
    "schema" TEXT,
    "data" BYTEA NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "ContentSnapshot_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "ContentSnapshot_createdAt_idx" ON "ContentSnapshot"("createdAt");
