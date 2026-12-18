BEGIN;

--
-- ACTION CREATE TABLE
--
CREATE TABLE "push_device" (
    "id" bigserial PRIMARY KEY,
    "userId" uuid NOT NULL,
    "token" text NOT NULL,
    "platform" text NOT NULL,
    "updatedAt" timestamp without time zone NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Indexes
CREATE UNIQUE INDEX "push_device_token_idx" ON "push_device" USING btree ("token");
CREATE INDEX "push_device_user_idx" ON "push_device" USING btree ("userId");


--
-- MIGRATION VERSION FOR medbridge
--
INSERT INTO "serverpod_migrations" ("module", "version", "timestamp")
    VALUES ('medbridge', '20261213021331981', now())
    ON CONFLICT ("module")
    DO UPDATE SET "version" = '20261213021331981', "timestamp" = now();

--
-- MIGRATION VERSION FOR serverpod
--
INSERT INTO "serverpod_migrations" ("module", "version", "timestamp")
    VALUES ('serverpod', '20260824182259319', now())
    ON CONFLICT ("module")
    DO UPDATE SET "version" = '20260824182259319', "timestamp" = now();

--
-- MIGRATION VERSION FOR serverpod_auth_idp
--
INSERT INTO "serverpod_migrations" ("module", "version", "timestamp")
    VALUES ('serverpod_auth_idp', '20261015164015382', now())
    ON CONFLICT ("module")
    DO UPDATE SET "version" = '20261015164015382', "timestamp" = now();

--
-- MIGRATION VERSION FOR serverpod_auth_core
--
INSERT INTO "serverpod_migrations" ("module", "version", "timestamp")
    VALUES ('serverpod_auth_core', '20260924105232991', now())
    ON CONFLICT ("module")
    DO UPDATE SET "version" = '20260924105232991', "timestamp" = now();


COMMIT;
