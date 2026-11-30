-- The admin panel's charts: every metric sampled every 10 minutes.
CREATE TABLE "metric_samples" (
    "id" BIGSERIAL NOT NULL,
    "metric" TEXT NOT NULL,
    "value" DOUBLE PRECISION NOT NULL,
    "at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "metric_samples_pkey" PRIMARY KEY ("id")
);

CREATE INDEX "metric_samples_metric_at_idx" ON "metric_samples"("metric", "at");
