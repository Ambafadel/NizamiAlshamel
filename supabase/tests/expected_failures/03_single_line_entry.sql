\set VERBOSITY verbose
-- expect-sqlstate: 23514
-- One line, even if it is "balanced" (0=0), is not a double entry.
set app.actor_id = '00000000-0000-0000-0000-000000000001';
begin;
insert into journal_entries (business_date, description, status)
values ('2027-01-09', 'قيد بسطر واحد', 'posted');
insert into journal_lines (entry_id, line_no, account_id, debit, credit, currency, fx_rate)
select e.id, 1, (select id from accounts where code = '1201'), 0, 0, 'YER', 1
from journal_entries e where e.description = 'قيد بسطر واحد';
set constraints all immediate;
commit;
