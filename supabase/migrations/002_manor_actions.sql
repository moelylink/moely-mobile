-- Deploy together with the RPC client. No changes to existing user_manor rows.
begin;
create table if not exists public.manor_operations (
  user_id uuid not null references public.user_manor(user_id) on delete cascade,
  action_id uuid not null,
  kind text not null,
  result jsonb not null,
  created_at timestamptz not null default clock_timestamp(),
  primary key (user_id, action_id)
);
alter table public.manor_operations enable row level security;
revoke all on public.manor_operations from public, anon, authenticated;

create or replace function public.claim_starter_skin(expected_user uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  skin text := (array['capoo','siamese','salary','shuitun','shengnv'])[1+floor(random()*5)::int];
  m public.user_manor;
begin
  if uid is null then raise insufficient_privilege; end if;
  if expected_user is not null and expected_user<>uid then raise insufficient_privilege; end if;
  insert into public.user_manor(user_id,current_skin,unlocked_skins)
  values(uid,skin,jsonb_build_array(skin)) on conflict (user_id) do nothing;
  select * into strict m from public.user_manor where user_id=uid;
  return to_jsonb(m);
end;
$$;

create or replace function public.apply_manor_action(
  action_id uuid, action_type text, payload jsonb, expected_updated_at timestamptz
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  m public.user_manor;
  op public.manor_operations;
  item text := payload->>'item';
  out_data jsonb := '{}';
  error_code text;
  cost numeric := 0;
  xp integer := 0;
  n integer;
  i integer;
  drawn_items jsonb := '[]'::jsonb;
  roll integer;
  prize integer;
  today text := to_char(clock_timestamp() at time zone 'Asia/Singapore','YYYY-MM-DD');
  foods text[] := array['fish','pudding','cake','burger','sushi','cookie'];
begin
  if uid is null then raise insufficient_privilege; end if;
  if (payload->>'owner')::uuid<>uid then raise insufficient_privilege; end if;
  select * into m from public.user_manor where user_id=uid for update;
  if not found then return jsonb_build_object('status','not_found'); end if;

  -- Lock the account before checking the receipt, including on response-loss retries.
  select * into op from public.manor_operations o
    where o.user_id=uid and o.action_id=$1;
  if found then
    if op.kind<>action_type and action_type<>'resolve' and op.kind<>'resolve' then
      raise exception 'operation id reused for a different action';
    end if;
    return op.result || jsonb_build_object('state',to_jsonb(m));
  end if;
  if action_type not in ('wallpaper','touch','study','sleep','finish_meal','resolve')
     and expected_updated_at is distinct from m.updated_at then
    return jsonb_build_object('status','conflict','state',to_jsonb(m));
  end if;

  case action_type
    -- An online request failed without a response. Fence off late delivery
    -- instead of executing an unseen purchase when the device reconnects.
    when 'resolve' then error_code := 'cancelled';
    when 'wallpaper' then m.feed_stock := m.feed_stock + 50;
    when 'daily' then
      if m.last_claim_date=today then error_code := 'already_claimed';
      else m.last_claim_date := today; m.feed_stock := m.feed_stock + 50; end if;
    when 'touch' then xp := greatest(1,least(2,(payload->>'xp')::int));
    when 'feed','double_feed','top_up' then
      if action_type<>'feed' then m.double_feed_card_count := m.double_feed_card_count-1; end if;
      m.feed_stock := m.feed_stock - case when action_type='double_feed' then 200 else 100 end;
    when 'finish_meal' then
      -- The meal's debit is also the unique reference for its completion.
      select * into op from public.manor_operations o where o.user_id=uid
        and o.action_id=(payload->>'meal')::uuid and o.kind in ('feed','double_feed','top_up')
        and o.result->>'status'='ok' and not (o.result ? 'finished');
      if not found then error_code := 'invalid_meal';
      else
        xp := case when op.kind='feed' then 10 else 20 end;
        update public.manor_operations o set result=o.result||'{"finished":true}'::jsonb
          where o.user_id=uid and o.action_id=op.action_id;
      end if;
    when 'speed' then m.speed_card_count := m.speed_card_count-1;
    when 'study','sleep' then
      n := (payload->>'steps')::int;
      if n is null or n not between 1 and 10000 then raise exception 'invalid steps'; end if;
      if action_type='study' then
        n := least(n,m.feed_stock/5);
        m.feed_stock := m.feed_stock-5*n;
        m.collected_stars := m.collected_stars+n*0.05;
      else
        m.collected_stars := m.collected_stars+n*0.1;
      end if;
      out_data := jsonb_build_object('steps',n);
    when 'buy' then
      case item
        when 'speed' then cost:=0.5; m.speed_card_count:=m.speed_card_count+1;
        when 'double' then cost:=0.3; m.double_feed_card_count:=m.double_feed_card_count+1;
        when '100', '200' then cost:=1; m.feed_stock:=m.feed_stock+200;
        when 'gourmet' then
          cost:=1;
          for i in 1..5 loop
            item:=foods[1+floor(random()*6)::int];
            n:=coalesce((m.gourmet_inventory->>item)::int,0);
            m.gourmet_inventory:=jsonb_set(m.gourmet_inventory,array[item],to_jsonb(n+1));
            drawn_items:=drawn_items||jsonb_build_array(item);
          end loop;
          out_data:=jsonb_build_object('items',drawn_items,'item',drawn_items->>0);
        else raise exception 'invalid product';
      end case;
    when 'gourmet' then
      n:=coalesce((m.gourmet_inventory->>item)::int,0);
      if n<=0 or not (item=any(foods)) then error_code:='insufficient';
      else
        m.gourmet_inventory:=jsonb_set(m.gourmet_inventory,array[item],to_jsonb(n-1));
        m.collected_stars:=m.collected_stars+case when item in ('burger','cookie') then 0.2 else 0.1 end;
        xp:=10;
      end if;
    when 'gallery' then
      if not m.is_custom_gallery_unlocked then cost:=20; m.is_custom_gallery_unlocked:=true; end if;
    when 'unlock','select_skin' then
      if item is null or item not in ('capoo','siamese','salary','shuitun','shengnv') then
        raise exception 'invalid skin';
      end if;
      if action_type='select_skin' then
        if not (m.unlocked_skins ? item) then error_code:='locked'; else m.current_skin:=item; end if;
      elsif not (m.unlocked_skins ? item) then
        cost:=20; m.unlocked_skins:=m.unlocked_skins||jsonb_build_array(item);
      end if;
    when 'wheel' then
      if m.feed_stock<100 then error_code:='insufficient';
      else
        roll:=floor(random()*100)::int;
        prize:=case when roll<10 then 0 when roll<30 then 1 when roll<45 then 2
          when roll<60 then 3 when roll<70 then 4 when roll<80 then 5 when roll<90 then 6 else 7 end;
        m.feed_stock:=m.feed_stock-100;
        if prize between 1 and 4 then m.feed_stock:=m.feed_stock+50*prize;
        elsif prize=5 then m.collected_stars:=m.collected_stars+1;
        elsif prize=6 then m.speed_card_count:=m.speed_card_count+1;
        elsif prize=7 then m.double_feed_card_count:=m.double_feed_card_count+1;
        end if;
        out_data:=jsonb_build_object('index',prize);
      end if;
    else raise exception 'unknown manor action';
  end case;

  if m.feed_stock<0 or m.speed_card_count<0 or m.double_feed_card_count<0
     or round(m.collected_stars::numeric,1)<cost then error_code:='insufficient'; end if;
  if error_code is null then
    update public.user_manor set
      updated_at=greatest(clock_timestamp(),m.updated_at+interval '1 microsecond'),
      feed_stock=m.feed_stock, collected_stars=round(m.collected_stars::numeric,1)-cost,
      speed_card_count=m.speed_card_count, double_feed_card_count=m.double_feed_card_count,
      level=m.level+(m.exp+xp)/100, exp=(m.exp+xp)%100,
      current_skin=m.current_skin, unlocked_skins=m.unlocked_skins,
      gourmet_inventory=m.gourmet_inventory, is_custom_gallery_unlocked=m.is_custom_gallery_unlocked,
      last_claim_date=m.last_claim_date
    where user_id=uid returning * into m;
    out_data:=out_data||jsonb_build_object('status','ok','applied_at',m.updated_at);
  else
    select * into m from public.user_manor where user_id=uid;
    out_data:=jsonb_build_object('status',error_code);
  end if;
  insert into public.manor_operations(user_id,action_id,kind,result)
    values(uid,$1,action_type,out_data);
  return out_data||jsonb_build_object('state',to_jsonb(m));
end;
$$;

revoke all on function public.claim_starter_skin(uuid) from public,anon;
revoke all on function public.apply_manor_action(uuid,text,jsonb,timestamptz) from public,anon;
grant execute on function public.claim_starter_skin(uuid) to authenticated;
grant execute on function public.apply_manor_action(uuid,text,jsonb,timestamptz) to authenticated;
revoke insert,update,delete on public.user_manor from public,anon,authenticated;
grant select on public.user_manor to authenticated;
commit;
