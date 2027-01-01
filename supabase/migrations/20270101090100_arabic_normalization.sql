-- ═══════════════════════════════════════════════════════════════════════════
--  0002 · تطبيع النص العربي — Arabic-aware normalization
--  المراجعة: البند #1 (المفتاح المركب النصي) والبند #13 (الأرقام العربية)
--  Depends on: 0001.
-- ═══════════════════════════════════════════════════════════════════════════
--
--  WHY THIS EXISTS
--  «تبانة» و«تبانه» و«تبانة » و«تبانـة» هي نفس الصنف بشرياً، لكنها أربعة نصوص
--  مختلفة حاسوبياً. Without normalization, the "unique" item list grows
--  duplicates and the same stock key splits into several balances — which is
--  exactly the silent corruption we are trying to design out.
--
--  Strategy: store the operator's text as typed (display), plus a derived
--  *_norm column used only for uniqueness/lookup.

create or replace function normalize_ar(input text)
returns text
language plpgsql
immutable
strict
as $$
declare
  s text := input;
begin
  -- 1. Unify alef forms: أ إ آ  →  ا   (must map 1:1, never delete)
  s := translate(s, U&'\0623\0625\0622', U&'\0627\0627\0627');
  -- 2. Alef wasla ٱ → ا
  s := replace(s, U&'\0671', U&'\0627');
  -- 3. Alef maqsura ى → ي
  s := translate(s, U&'\0649', U&'\064A');
  -- 4. Ta marbuta ة → ه
  s := translate(s, U&'\0629', U&'\0647');
  -- 5. Drop tatweel ـ (purely decorative elongation)
  s := replace(s, U&'\0640', '');
  -- 6. Drop harakat/tashkeel U+064B..U+0652 and dagger alef U+0670
  s := translate(
         s,
         U&'\064B\064C\064D\064E\064F\0650\0651\0652\0670',
         ''
       );
  -- 7. Arabic-Indic digits ٠١٢٣٤٥٦٧٨٩ and Eastern ۰۱۲۳۴۵۶۷۸۹ → ASCII 0-9
  s := translate(s, U&'\0660\0661\0662\0663\0664\0665\0666\0667\0668\0669',
                    '0123456789');
  s := translate(s, U&'\06F0\06F1\06F2\06F3\06F4\06F5\06F6\06F7\06F8\06F9',
                    '0123456789');
  -- 8. Arabic decimal separator ٫ and thousands separator ٬ → . and ,
  s := translate(s, U&'\066B', '.');
  s := translate(s, U&'\066C', ',');
  -- 9. Collapse all whitespace (incl. non-breaking space) to a single space
  s := regexp_replace(s, '[[:space:]\u00A0]+', ' ', 'g');
  -- 10. Case-fold for Latin parts (item codes like "FT", "A+")
  s := lower(btrim(s));

  return s;
end;
$$;

comment on function normalize_ar(text) is
  'Canonical form for uniqueness: unifies alef/ya/ta-marbuta, strips '
  'tashkeel+tatweel, converts Arabic-Indic digits, collapses whitespace.';

-- ── Locale-aware numeric parsing (review #13) ────────────────────────────
-- A clerk types «٢٥٠٬٥» or «250,5» or «250.5». All three must mean 250.5.
create or replace function parse_qty(input text)
returns numeric
language plpgsql
immutable
as $$
declare s text;
begin
  if input is null or btrim(input) = '' then
    return null;
  end if;
  s := normalize_ar(input);
  s := replace(s, ' ', '');
  -- If both separators appear, the last one is the decimal separator.
  if s ~ ',' and s ~ '\.' then
    if position(',' in s) > position('.' in s) then
      s := replace(replace(s, '.', ''), ',', '.');
    else
      s := replace(s, ',', '');
    end if;
  elsif s ~ ',' then
    -- 1,234 (exactly 3 digits after a single comma) is a thousands separator.
    if s ~ '^[0-9]+,[0-9]{3}$' then
      s := replace(s, ',', '');
    else
      s := replace(s, ',', '.');
    end if;
  end if;
  if s !~ '^-?[0-9]+(\.[0-9]+)?$' then
    raise exception 'قيمة رقمية غير صالحة / invalid numeric value: %', input
      using errcode = '22023';
  end if;
  return s::numeric;
end;
$$;

comment on function parse_qty(text) is
  'Parses Arabic-Indic digits and either decimal separator into numeric.';

-- ── Codes are stricter than names ────────────────────────────────────────
-- Business codes (FT, A+, 200/300, كرتون 10kg) must never contain whitespace:
-- Excel copy-paste reliably introduces stray spaces, and «كرتون 10kg» vs
-- «كرتون10kg» must resolve to one package, not two.
create or replace function normalize_code(input text)
returns text
language sql
immutable
as $$
  select nullif(regexp_replace(normalize_ar(input), '[[:space:]]+', '', 'g'), '');
$$;

comment on function normalize_code(text) is
  'Canonical key for codes: normalized plus all whitespace removed.';
