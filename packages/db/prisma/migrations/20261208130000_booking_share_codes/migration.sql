-- A code that shares one booking, and quick look-up of a scanned ticket.
ALTER TABLE "EmailVerification" ADD COLUMN "orderReference" TEXT;
CREATE INDEX "SmeetzOrderLine_barcode_idx" ON "SmeetzOrderLine"("barcode");
CREATE INDEX "SmeetzOrderLine_qrCode_idx" ON "SmeetzOrderLine"("qrCode");
