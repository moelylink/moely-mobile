-- Keep the existing RPC signature, grants, asset rows and receipt IDs.
begin;
create index if not exists manor_wallpaper_by_day
  on public.manor_operations(user_id,created_at)
  where kind='wallpaper' and result->>'status'='ok';

create index if not exists manor_latest_study
  on public.manor_operations(user_id,created_at desc)
  where kind='study' and result ? 'carry_step';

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
  balance numeric;
  carry integer;
  earned_tenths integer;
  xp integer := 0;
  n integer;
  i integer;
  drawn_items jsonb := '[]'::jsonb;
  roll integer;
  prize integer;
  settled_at timestamptz;
  day_start timestamptz;
  today text;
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

  -- Count successful receipts under the same user row lock as the credit.
  -- An offline reward belongs to the day it is settled, in UTC+8.
  settled_at := clock_timestamp();
  today := to_char(settled_at at time zone 'Asia/Singapore','YYYY-MM-DD');
  day_start := date_trunc('day',settled_at at time zone 'Asia/Singapore') at time zone 'Asia/Singapore';
  -- Do all arithmetic in numeric. Truncate legacy balances before spending.
  balance := floor(m.collected_stars::numeric*10)/10;
  case action_type
    -- An online request failed without a response. Fence off late delivery
    -- instead of executing an unseen purchase when the device reconnects.
    when 'resolve' then error_code := 'cancelled';
    when 'wallpaper' then
      select count(*) into n from public.manor_operations o
       where o.user_id=uid and o.kind='wallpaper' and o.result->>'status'='ok'
         and o.created_at>=day_start and o.created_at<day_start+interval '24 hours';
      if n>=3 then
        error_code:='daily_limit';
      else
        m.feed_stock:=m.feed_stock+50;
      end if;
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
        -- Two paid study steps earn one tenth. Keep only an unpaired step
        -- in the receipt, never a fractional tenth in the star balance.
        select (o.result->>'carry_step')::int into carry
          from public.manor_operations o
          where o.user_id=uid and o.kind='study' and o.result ? 'carry_step'
          order by o.created_at desc limit 1;
        carry := coalesce(carry,0);
        earned_tenths := (n+carry)/2;
        out_data := jsonb_build_object('carry_step',(n+carry)%2);
      else
        earned_tenths := n;
      end if;
      balance := balance+earned_tenths*0.1;
      out_data := out_data||jsonb_build_object('steps',n,'earned_tenths',earned_tenths);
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
        balance:=balance+case when item in ('burger','cookie') then 0.2 else 0.1 end;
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
        elsif prize=5 then balance:=balance+1;
        elsif prize=6 then m.speed_card_count:=m.speed_card_count+1;
        elsif prize=7 then m.double_feed_card_count:=m.double_feed_card_count+1;
        end if;
        out_data:=jsonb_build_object('index',prize);
      end if;
    else raise exception 'unknown manor action';
  end case;

  if m.feed_stock<0 or m.speed_card_count<0 or m.double_feed_card_count<0
     or balance<cost then error_code:='insufficient'; end if;
  if error_code is null then
    update public.user_manor set
      updated_at=greatest(clock_timestamp(),m.updated_at+interval '1 microsecond'),
      feed_stock=m.feed_stock, collected_stars=floor((balance-cost)*10)/10,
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
  if action_type='wallpaper' then
    out_data:=out_data||jsonb_build_object('reward_day',today,
      'reward_count',least(3,n+1));
  end if;
  insert into public.manor_operations(user_id,action_id,kind,result,created_at)
    values(uid,$1,action_type,out_data,settled_at);
  return out_data||jsonb_build_object('state',to_jsonb(m));
end;
$$;

commit;
