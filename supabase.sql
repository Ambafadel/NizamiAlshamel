-- شغّل هذا الملف مرة واحدة في Supabase: SQL Editor
create table if not exists members (email text primary key);
create sequence if not exists records_rev;
create table if not exists records (
  col text not null, id text not null, data jsonb, deleted boolean not null default false,
  rev bigint not null, updated_by text, updated_at timestamptz not null default now(),
  primary key (col, id));
create index if not exists records_rev_idx on records (rev);
create table if not exists history (like records);

create or replace function is_member() returns boolean language sql stable security definer set search_path = public as
$$ select exists(select 1 from members where lower(email) = lower(auth.jwt() ->> 'email')) $$;

alter table members enable row level security;
alter table records enable row level security;
alter table history enable row level security;
drop policy if exists read_records on records;
create policy read_records on records for select to authenticated using (is_member());
grant select on records to authenticated;

create or replace function push_records(items jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x jsonb; cur records; result jsonb := '[]';
begin
  if not is_member() then raise exception 'not allowed' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(7421);  -- ترتيب أرقام المراجعة = ترتيب الحفظ
  for x in select * from jsonb_array_elements(items) loop
    select * into cur from records where col = x->>'col' and id = x->>'id';
    if found and cur.rev <> (x->>'base')::bigint then
      result := result || jsonb_build_object('ok', false, 'col', cur.col, 'id', cur.id,
        'data', cur.data, 'deleted', cur.deleted, 'rev', cur.rev);
    else
      insert into records values (x->>'col', x->>'id', x->'data', (x->>'deleted')::boolean,
        nextval('records_rev'), auth.jwt() ->> 'email', now())
      on conflict (col, id) do update set data = excluded.data, deleted = excluded.deleted,
        rev = excluded.rev, updated_by = excluded.updated_by, updated_at = excluded.updated_at
      returning * into cur;
      insert into history select cur.*;  -- سجل رقابة على الخادم
      result := result || jsonb_build_object('ok', true, 'col', cur.col, 'id', cur.id, 'rev', cur.rev);
    end if;
  end loop;
  return result;
end $$;
revoke execute on function push_records(jsonb) from public, anon;
grant execute on function push_records(jsonb) to authenticated;

-- أضف بريد كل مستخدم مسموح له (عدّل السطر التالي ثم شغّله)
-- insert into members values ('you@example.com');
