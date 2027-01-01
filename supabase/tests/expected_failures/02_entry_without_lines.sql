\set VERBOSITY verbose
-- expect-sqlstate: 23514
-- A posted entry with no lines is meaningless and must be rejected.
set app.actor_id = '00000000-0000-0000-0000-000000000001';
begin;
insert into journal_entries (business_date, description, status)
values ('2027-01-09', 'قيد بلا سطور', 'posted');
set constraints all immediate;
commit;
