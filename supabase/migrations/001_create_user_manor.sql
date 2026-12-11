-- ============================================================
-- 萌哩小屋 (user_manor) 云端存档表建表及 RLS 权限脚本
-- 适用于 Supabase PostgreSQL
-- ============================================================

-- 1. 创建萌哩小屋云端存档表 user_manor
CREATE TABLE IF NOT EXISTS public.user_manor (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  collected_stars double precision NOT NULL DEFAULT 0.0,
  feed_stock integer NOT NULL DEFAULT 200,
  speed_card_count integer NOT NULL DEFAULT 0,
  double_feed_card_count integer NOT NULL DEFAULT 0,
  level integer NOT NULL DEFAULT 1,
  exp integer NOT NULL DEFAULT 0,
  current_skin text NOT NULL DEFAULT 'capoo',
  unlocked_skins jsonb NOT NULL DEFAULT '[]'::jsonb,
  gourmet_inventory jsonb NOT NULL DEFAULT '{"fish": 2, "pudding": 1, "cake": 1}'::jsonb,
  is_custom_gallery_unlocked boolean NOT NULL DEFAULT false,
  last_claim_date text NOT NULL DEFAULT '',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- 2. 开启 RLS (行级安全)
ALTER TABLE public.user_manor ENABLE ROW LEVEL SECURITY;

-- 3. 配置 RLS 策略：仅允许用户读写自己的庄园记录
DROP POLICY IF EXISTS "Users can view own manor" ON public.user_manor;
CREATE POLICY "Users can view own manor"
  ON public.user_manor
  FOR SELECT
  USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can insert own manor" ON public.user_manor;
CREATE POLICY "Users can insert own manor"
  ON public.user_manor
  FOR INSERT
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can update own manor" ON public.user_manor;
CREATE POLICY "Users can update own manor"
  ON public.user_manor
  FOR UPDATE
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);
