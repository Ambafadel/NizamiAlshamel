\set VERBOSITY verbose
-- expect-sqlstate: 23514
-- A journal entry whose debits (100) do not equal its credits (90) must be
-- rejected when the transaction commits.
set app.actor_id = '00000000-0000-0000-0000-000000000001';
begin;
insert into journal_entries (business_date, description, status)
values ('2027-01-09', 'قيد مكسور', 'posted');
insert into journal_lines (entry_id, line_no, account_id, debit, credit, currency, fx_rate)
select e.id, 1, (select id from accounts where code = '1201'), 100, 0, 'YER', 1
from journal_entries e where e.description = 'قيد مكسور';
insert into journal_lines (entry_id, line_no, account_id, debit, credit, currency, fx_rate)
select e.id, 2, (select id from accounts where code = '2101'), 0, 90, 'YER', 1
from journal_entries e where e.description = 'قيد مكسور';
set constraints all immediate;
commit;
