-- شغّل هذا الملف مرة واحدة في Supabase: SQL Editor
create table if not exists members (email text primary key);
-- الأدوار: manager المدير، store أمين المخزن، accountant المحاسب
alter table members add column if not exists role text not null default 'manager' check (role in ('manager','store','accountant'));
alter table members alter column role set default 'store';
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

create or replace function my_role() returns jsonb language sql stable security definer set search_path = public as
$$ select to_jsonb(role) from members where lower(email) = lower(auth.jwt() ->> 'email') $$;

create or replace function push_records(items jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x jsonb; cur records; result jsonb := '[]'; r text; found_row boolean; allowed boolean;
begin
  r := my_role() #>> '{}';
  if r is null then raise exception 'not allowed' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(7421);  -- ترتيب أرقام المراجعة = ترتيب الحفظ
  for x in select * from jsonb_array_elements(items) loop
    select * into cur from records where col = x->>'col' and id = x->>'id';
    found_row := found;
    allowed := r = 'manager'
      -- غير المدير: إضافة سندات جديدة فقط، دون تجاوز
      or (not found_row and not (x->>'deleted')::boolean
          and ((r = 'store' and x->>'col' in ('rec','pak')) or (r = 'accountant' and x->>'col' = 'out'))
          and coalesce((x->'data'->>'extra')::numeric, 0) = 0 and coalesce((x->'data'->>'over')::boolean, false) = false)
      -- أو إضافة مورد/جهة إلى القوائم دون حذف أو تغيير غيرها
      or (found_row and x->>'col' = 'meta' and x->>'id' = 'lists' and not (x->>'deleted')::boolean
          and (x->'data') @> cur.data and (x->'data'->'items') <@ (cur.data->'items')
          and (x->'data'->'sizes') <@ (cur.data->'sizes') and (x->'data'->'packs') <@ (cur.data->'packs'));
    if not allowed then
      result := result || jsonb_build_object('ok', false, 'denied', true, 'col', x->>'col', 'id', x->>'id',
        'data', case when found_row then cur.data end, 'deleted', coalesce(cur.deleted, false),
        'rev', case when found_row then cur.rev end);
    elsif found_row and cur.rev <> (x->>'base')::bigint then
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
revoke execute on function my_role() from public, anon;
grant execute on function my_role() to authenticated;

-- أضف بريد كل مستخدم مسموح له (عدّل السطر التالي ثم شغّله)
-- insert into members (email, role) values ('you@example.com', 'manager');
