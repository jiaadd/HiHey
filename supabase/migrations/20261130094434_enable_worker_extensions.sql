-- Enable infrastructure used by the separately provisioned HiHey operations/cleanup jobs.
create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;
