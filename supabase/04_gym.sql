-- Gym sessions by groups. One row per date: title + groups jsonb
-- groups = [{"name":"A","ex":[{"n":"Back squat","d":"3x5","p":80,"note":""}],"players":["<uuid>",...]}]
create table if not exists gym_sessions(
  date date primary key, title text not null default '', groups jsonb not null default '[]'::jsonb,
  t timestamptz not null default now());
alter table gym_sessions enable row level security;

create or replace function staff_gym(p_code text,p_days int default 60) returns jsonb language plpgsql security definer set search_path=public as $$
begin perform _staff(p_code);
  return coalesce((select jsonb_agg(jsonb_build_object('date',date,'title',title,'groups',groups) order by date)
    from gym_sessions where date>current_date-least(greatest(coalesce(p_days,60),1),3650)),'[]'::jsonb); end $$;

-- p_groups null deletes the session of that date
create or replace function staff_save_gym(p_code text,p_date date,p_title text,p_groups jsonb) returns void language plpgsql security definer set search_path=public as $$
begin perform _staff(p_code);
  if p_groups is null then delete from gym_sessions where date=p_date; return; end if;
  if jsonb_typeof(p_groups)<>'array' or jsonb_array_length(p_groups)>8 or length(p_groups::text)>60000 then raise exception 'invalid groups'; end if;
  insert into gym_sessions(date,title,groups) values(p_date,left(coalesce(p_title,''),80),p_groups)
  on conflict(date) do update set title=excluded.title,groups=excluded.groups,t=now(); end $$;

-- A player only receives their own group (yesterday to 14 days ahead)
create or replace function player_gym(p_code text) returns jsonb language plpgsql security definer set search_path=public as $$
declare v uuid:=_pid(p_code); begin
  return coalesce((select jsonb_agg(jsonb_build_object('date',s.date,'title',s.title,'group',g->>'name','ex',g->'ex','size',jsonb_array_length(coalesce(g->'players','[]'::jsonb)),
      'groups',(select jsonb_agg(jsonb_build_object('name',g2->>'name','first',g2->'ex'->0->>'n')) from jsonb_array_elements(s.groups) g2)) order by s.date)
    from gym_sessions s cross join lateral jsonb_array_elements(s.groups) g
    where s.date between current_date-1 and current_date+14 and coalesce(g->'players','[]'::jsonb) ? v::text),'[]'::jsonb); end $$;

grant execute on function staff_gym(text,int), staff_save_gym(text,date,text,jsonb), player_gym(text) to anon, authenticated;
