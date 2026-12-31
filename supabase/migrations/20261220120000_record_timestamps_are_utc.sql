-- 記録時刻を UTC の瞬間として保存した行を区別する。
-- 既存行は default false のまま。旧アプリはオフセット無しの壁時計を送り続け、
-- フラグも false のままなので、新しいアプリは壁時計として読める。
-- 本番には既に列がある。このファイルはリポジトリ用で、この作業からは適用しない。

begin;

alter table public.food_entries
  add column if not exists timestamps_are_utc boolean not null default false;

alter table public.exercise_entries
  add column if not exists timestamps_are_utc boolean not null default false;

alter table public.weight_entries
  add column if not exists timestamps_are_utc boolean not null default false;

alter table public.alcohol_entries
  add column if not exists timestamps_are_utc boolean not null default false;

alter table public.health_snapshots
  add column if not exists timestamps_are_utc boolean not null default false;

alter table public.saved_foods
  add column if not exists timestamps_are_utc boolean not null default false;

alter table public.meal_templates
  add column if not exists timestamps_are_utc boolean not null default false;

alter table public.meal_template_items
  add column if not exists timestamps_are_utc boolean not null default false;

alter table public.workout_templates
  add column if not exists timestamps_are_utc boolean not null default false;

comment on column public.food_entries.timestamps_are_utc is
  'true なら logged_at は UTC の瞬間。false は旧形式で、UTC の壁時計が記録時のローカル時刻。';

comment on column public.exercise_entries.timestamps_are_utc is
  'true なら logged_at は UTC の瞬間。false は旧形式で、UTC の壁時計が記録時のローカル時刻。';

comment on column public.weight_entries.timestamps_are_utc is
  'true なら recorded_at は UTC の瞬間。false は旧形式で、UTC の壁時計が記録時のローカル時刻。';

comment on column public.alcohol_entries.timestamps_are_utc is
  'true なら consumed_at は UTC の瞬間。false は旧形式で、UTC の壁時計が記録時のローカル時刻。';

comment on column public.health_snapshots.timestamps_are_utc is
  'true なら weight_measured_at は UTC の瞬間。false は旧形式。';

comment on column public.saved_foods.timestamps_are_utc is
  'true なら作成・更新・利用時刻は UTC の瞬間。false は旧形式。';

comment on column public.meal_templates.timestamps_are_utc is
  'true なら作成・更新・利用時刻は UTC の瞬間。false は旧形式。';

comment on column public.meal_template_items.timestamps_are_utc is
  'true なら snapshot_saved_at は UTC の瞬間。false は旧形式。';

comment on column public.workout_templates.timestamps_are_utc is
  'true なら作成・更新・利用時刻は UTC の瞬間。false は旧形式。';

commit;
