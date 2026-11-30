-- The accounts, for the admin panel: every player with a character or a spell
-- so far, their email unknown until their next login.
CREATE TABLE "accounts" (
    "uid" TEXT NOT NULL,
    "email" TEXT,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "last_seen" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "accounts_pkey" PRIMARY KEY ("uid")
);

INSERT INTO "accounts" ("uid", "created_at", "last_seen")
SELECT "uid", MIN("at"), MAX("at") FROM (
    SELECT "uid", "updated_at" AS "at" FROM "characters"
    UNION ALL SELECT "uid", "created_at" FROM "characters"
    UNION ALL SELECT "uid", "updated_at" FROM "spells"
) AS "seen"
GROUP BY "uid";
