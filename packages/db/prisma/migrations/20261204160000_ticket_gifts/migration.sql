-- Gift Ticket: one ticket a booker has handed to someone else's account.
CREATE TABLE "TicketGift" (
    "id" TEXT NOT NULL,
    "fromUserId" TEXT NOT NULL,
    "toEmail" TEXT NOT NULL,
    "toUserId" TEXT,
    "orderReference" TEXT NOT NULL,
    "barcode" TEXT NOT NULL,
    "sends" INTEGER NOT NULL DEFAULT 1,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "claimedAt" TIMESTAMP(3),
    "revokedAt" TIMESTAMP(3),

    CONSTRAINT "TicketGift_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "TicketGift_orderReference_barcode_key" ON "TicketGift"("orderReference", "barcode");
CREATE INDEX "TicketGift_fromUserId_idx" ON "TicketGift"("fromUserId");
CREATE INDEX "TicketGift_toEmail_idx" ON "TicketGift"("toEmail");
CREATE INDEX "TicketGift_toUserId_idx" ON "TicketGift"("toUserId");

ALTER TABLE "TicketGift" ADD CONSTRAINT "TicketGift_fromUserId_fkey" FOREIGN KEY ("fromUserId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "TicketGift" ADD CONSTRAINT "TicketGift_toUserId_fkey" FOREIGN KEY ("toUserId") REFERENCES "User"("id") ON DELETE SET NULL ON UPDATE CASCADE;
