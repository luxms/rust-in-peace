-- Seed corpus for the pgnats driver: a valid exercise of each API family.
-- The driver prefixes `CREATE EXTENSION IF NOT EXISTS pgnats;` and starts a
-- local JetStream-enabled NATS server before executing this.

SELECT * FROM pgnats_version();

-- Core NATS publish (valid subjects/payloads).
SELECT nats_publish_text('test.seed', 'hello', NULL, NULL);
SELECT nats_publish_json('test.seed', '{"k":1}'::json, NULL, NULL);
SELECT nats_publish_jsonb('test.seed', '{"k":1}'::jsonb, NULL, NULL);
SELECT nats_publish_binary('test.seed', E'\\x0102'::bytea, NULL, NULL);

-- JetStream publish.
SELECT nats_publish_text_stream('test.seed', 'hello-stream', NULL);

-- KV.
SELECT nats_put_text('pgnats_seed', 'k', 'v');
SELECT nats_get_text('pgnats_seed', 'k');
SELECT nats_put_jsonb('pgnats_seed', 'j', '{"a":1}'::jsonb);
SELECT nats_get_jsonb('pgnats_seed', 'j');
SELECT nats_delete_value('pgnats_seed', 'k');

-- Object store.
SELECT nats_put_file('pgnats_seed_store', 'f.bin', E'\\x0102'::bytea);
SELECT * FROM nats_get_file_info('pgnats_seed_store', 'f.bin');
SELECT * FROM nats_get_file_list('pgnats_seed_store');
SELECT nats_get_file('pgnats_seed_store', 'f.bin');

SELECT * FROM nats_get_server_info();

-- Subscription lifecycle with a well-formed callback.
CREATE OR REPLACE FUNCTION public.pgnats_seed_cb(bytea) RETURNS void
LANGUAGE sql AS 'SELECT';
SELECT nats_subscribe('test.seed', 'public.pgnats_seed_cb(bytea)'::regprocedure::oid);
SELECT nats_unsubscribe('test.seed', 'public.pgnats_seed_cb(bytea)'::regprocedure::oid);
